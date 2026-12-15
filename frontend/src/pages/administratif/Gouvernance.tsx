import { useEffect, useId, useRef, useState, type FormEvent } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { Link, useNavigate, useSearchParams } from "react-router";
import { messageRefus, refusDe, type GroupeOptions, type Option } from "../../api/administratif";
import { confirmerUbo, enregistrerMandat, supprimerMandat, useGouvernance, type Gouvernance as DonneesGouvernance, type Mandat, type SaisieMandat } from "../../api/administratifGouvernance";
import { bouton, carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { ChoixCherche } from "./ChoixCherche";
import { champ, etiquette, secondaire } from "./FormulaireDepense";
import { Fermer, avec as avecBase, jour, useTitreFiche } from "./PiecesCommunes";
import { Tiroir } from "../../ui/Tiroir";

// v2 (A18) : la Gouvernance d'une structure (v1 `administratio/governance`).
// Le conseil d'administration (mandats en fonction avec ce qui demande un
// geste, puis l'historique), l'approbation des comptes, le registre UBO et le
// registre des membres. Les registres légaux se lisent tels qu'ils sont tenus :
// un mandat qui prend fin reçoit sa date de fin effective et passe dans
// l'historique ; la suppression ne sert qu'à corriger une erreur de saisie.
// Le tiroir (`?piece=` un id, ou `nouveau`) inscrit ou corrige un mandat
// (admins du hub).

const BASE = "/administratif/gouvernance";
const avec = (params: URLSearchParams, changements: Record<string, string | null>) => avecBase(BASE, params, changements);

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
const sansAccents = (s: string) => s.normalize("NFD").replace(/[̀-ͯ]/g, "").toLowerCase();
// Les listes du formulaire viennent entières avec l'écran : on cherche dedans.
const chercheur = (options: Option[]) => (q: string) => {
  const t = sansAccents(q.trim());
  return Promise.resolve<GroupeOptions[]>([{ libelle: null, options: t ? options.filter((o) => sansAccents(o.libelle).includes(t)) : options }]);
};
const mandatsTermines = (n: number) => (n === 1 ? "1 mandat terminé" : `${n} mandats terminés`);
const effectifs = (n: number) => (n === 0 ? "Aucun membre effectif" : n === 1 ? "1 membre effectif" : `${n} membres effectifs`);
const sansDomicile = (n: number) => (n === 1 ? "1 membre effectif sans domicile au registre" : `${n} membres effectifs sans domicile au registre`);

// La gouvernance d'une structure (le cas sans structure est rendu à part).
type Tenue = DonneesGouvernance & {
  structure: NonNullable<DonneesGouvernance["structure"]>;
  ubo: NonNullable<DonneesGouvernance["ubo"]>;
  registre: NonNullable<DonneesGouvernance["registre"]>;
};

const TONS_ALERTE: Record<string, string> = { expiring: "bg-tuile-ble text-ton-attention" };
const tonAlerte = (cle: string) => TONS_ALERTE[cle] ?? "bg-tuile-rose text-ton-erreur";

// Rend le focus au lien d'un mandat, où qu'il soit passé (en fonction ou dans
// l'historique, qu'on déplie alors).
function lienDuMandat(id: number | null): HTMLElement | null {
  const lien = id === null ? null : document.querySelector<HTMLElement>(`[data-cle="${id}"] [data-ouvre-tiroir]`);
  const details = lien?.closest("details");
  if (details && !details.open) details.open = true;
  return lien ?? document.querySelector<HTMLElement>("main h1");
}

export function Gouvernance() {
  const [params] = useSearchParams();
  const naviguer = useNavigate();
  const lentille = useLentilleAdministratif();
  const requete = useGouvernance(params, lentille === true);
  const piece = params.get("piece");
  const [annonce, setAnnonce] = useState("");
  // Après un enregistrement ou une suppression, où rendre le focus.
  const retourApres = useRef<number | null | undefined>(undefined);
  const fermer = () => naviguer(avec(params, { piece: null }), { replace: true });

  return (
    <CadreAdministratif
      titre="Gouvernance"
      ecran="governance"
      lentille={lentille}
      requete={requete}
      structureRequise
      sousTitre={(g) =>
        g.structure ? `Ce que ${g.structure.nom} doit tenir à côté de ses comptes : son conseil d'administration, son registre UBO et son registre des membres.` : "Le conseil d'administration, le registre UBO et le registre des membres d'une structure."
      }
      actions={(g) =>
        g.admin &&
        g.structure && (
          <Link to={avec(params, { piece: "nouveau" })} className={`${bouton.replace("rounded-full", "rounded-icone")} bg-vert-action text-white hover:bg-vert-action-fort`}>
            <span aria-hidden="true">+</span>Nouveau mandat
          </Link>
        )
      }
    >
      {(g) => {
        if (!g.structure || !g.ubo || !g.registre)
          return (
            <div className={`${carte} p-6`} data-testid="sans-structure">
              <h2 className="m-0 text-xl font-black text-encre">Aucune structure pour l'instant</h2>
              <p className="mb-0 mt-2 text-encre-douce">La gouvernance se tient par structure : son conseil, son registre UBO et son registre des membres.</p>
            </div>
          );
        const donnees = { ...g, structure: g.structure, ubo: g.ubo, registre: g.registre };
        const tous = [...g.conseil.en_fonction, ...g.conseil.termines];
        const courant = piece === "nouveau" ? null : (tous.find((m) => m.id === Number(piece)) ?? null);
        return (
          <div className="flex min-w-0 flex-col gap-8" aria-busy={requete.isPlaceholderData || undefined}>
            <p role="status" className="sr-only" data-testid="annonce">
              {annonce}
            </p>
            <Conseil g={donnees} params={params} />
            <Comptes g={donnees} />
            <Ubo g={donnees} annoncer={setAnnonce} />
            <Registre g={donnees} />
            {g.admin && g.options && piece !== null && (piece === "nouveau" || courant) && (
              <TiroirMandat
                key={piece}
                mandat={courant}
                g={donnees}
                onFermer={fermer}
                annoncer={setAnnonce}
                onFini={(id) => {
                  retourApres.current = id;
                  fermer();
                }}
                onSupprime={(id) => {
                  // Le focus va au mandat voisin (suivant, sinon précédent).
                  const ids = tous.map((m) => m.id);
                  const i = ids.indexOf(id);
                  retourApres.current = ids[i + 1] ?? ids[i - 1] ?? null;
                  fermer();
                }}
                retour={() => {
                  const cible = retourApres.current;
                  if (cible === undefined) return null;
                  retourApres.current = undefined;
                  return lienDuMandat(cible);
                }}
              />
            )}
          </div>
        );
      }}
    </CadreAdministratif>
  );
}

// ── Le conseil d'administration ──────────────────────────────────────────────

function Conseil({ g, params }: { g: DonneesGouvernance; params: URLSearchParams }) {
  const { en_fonction, termines } = g.conseil;
  return (
    <section aria-labelledby="gouv-conseil" className="flex flex-col gap-3" data-testid="conseil">
      <div>
        <h2 id="gouv-conseil" className="m-0 text-lg font-black text-encre">
          Conseil d'administration
        </h2>
        <p className="m-0 mt-1 max-w-3xl text-sm text-texte-discret">
          Chaque nomination et chaque fin de mandat se déposent au greffe pour publication aux annexes du Moniteur belge, dans le mois.
        </p>
      </div>
      {en_fonction.length === 0 ? (
        <p className={`${carte} m-0 p-4 text-sm text-encre-douce`} data-testid="conseil-vide">
          Aucun mandat en cours n'est encore inscrit.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0" aria-label="Mandats en fonction" data-testid="mandats-en-fonction">
          {en_fonction.map((m) => (
            <li key={m.id} data-cle={m.id} className={`${carte} flex flex-col gap-2 p-4 sm:flex-row sm:items-start sm:justify-between`}>
              <div className="flex min-w-0 flex-col gap-1">
                <p className="m-0 flex flex-wrap items-baseline gap-x-2">
                  <span className="break-words font-bold text-encre">{m.full_name}</span>
                  <span className="text-sm text-encre-douce">{m.role.libelle}</span>
                </p>
                <dl className="m-0 grid grid-cols-[auto_1fr] gap-x-3 gap-y-0.5 text-sm text-encre-douce">
                  <dt className="text-texte-discret">Depuis le</dt>
                  <dd className="m-0 tabular-nums">
                    {jour(m.starts_on)}
                    {m.nomme_par && <span className="block text-xs text-texte-discret">{m.nomme_par}</span>}
                  </dd>
                  <dt className="text-texte-discret">Jusqu'au</dt>
                  <dd className="m-0 tabular-nums">{m.ends_on ? jour(m.ends_on) : "Durée indéterminée"}</dd>
                  <dt className="text-texte-discret">Publié au Moniteur</dt>
                  <dd className="m-0 tabular-nums">{m.published_on ? jour(m.published_on) : "Pas encore"}</dd>
                </dl>
              </div>
              <div className="flex flex-wrap items-center gap-2 sm:justify-end">
                {m.alertes.length > 0 && (
                  <ul className="m-0 flex list-none flex-wrap gap-1 p-0" aria-label="À faire">
                    {m.alertes.map((a) => (
                      <li key={a.cle} data-alerte={a.cle} className={`rounded-full px-2 py-0.5 text-xs font-bold ${tonAlerte(a.cle)}`}>
                        {a.libelle}
                      </li>
                    ))}
                  </ul>
                )}
                {g.admin && (
                  <Link to={avec(params, { piece: String(m.id) })} data-ouvre-tiroir="" className={secondaire}>
                    Modifier<span className="sr-only"> le mandat de {m.full_name}</span>
                  </Link>
                )}
              </div>
            </li>
          ))}
        </ul>
      )}
      {termines.length > 0 && (
        <details className="text-sm" data-testid="mandats-termines">
          <summary className={`inline-flex min-h-11 cursor-pointer items-center rounded-lg font-bold text-encre-douce ${focus}`}>{mandatsTermines(termines.length)}</summary>
          <ul className="m-0 mt-1 flex list-none flex-col gap-1 p-0 text-encre-douce">
            {termines.map((m) => (
              <li key={m.id} data-cle={m.id} className="flex flex-wrap items-center gap-x-2">
                <span className="break-words">
                  {m.full_name} · {m.role.libelle} · {jour(m.starts_on)} au {jour(m.ended_on ?? m.ends_on ?? m.starts_on)}
                </span>
                {g.admin && (
                  <Link
                    to={avec(params, { piece: String(m.id) })}
                    data-ouvre-tiroir=""
                    className={`inline-flex min-h-11 items-center font-bold text-[var(--color-pole-heroes)] underline ${focus}`}
                  >
                    Modifier<span className="sr-only"> le mandat de {m.full_name}</span>
                  </Link>
                )}
              </li>
            ))}
          </ul>
        </details>
      )}
    </section>
  );
}

// ── L'approbation des comptes (écran v1 de l'exercice) ───────────────────────

function Comptes({ g }: { g: Tenue }) {
  return (
    <section aria-labelledby="gouv-comptes" className="flex flex-col gap-3" data-testid="comptes">
      <h2 id="gouv-comptes" className="m-0 text-lg font-black text-encre">
        Approbation des comptes
      </h2>
      {g.comptes.length === 0 ? (
        <p className={`${carte} m-0 p-4 text-sm text-encre-douce`}>Aucun exercice terminé pour l'instant.</p>
      ) : (
        <ul className={`${carte} m-0 flex list-none flex-col divide-y divide-encre/7 p-0`}>
          {g.comptes.map((y) => (
            <li key={y.id}>
              <Lien
                url={y.url}
                data-etape={y.etape}
                className={`flex min-h-11 flex-wrap items-center justify-between gap-2 px-4 py-3 text-sm no-underline hover:bg-survol-liste ${focus}`}
              >
                <span className="font-bold text-encre">{y.titre}</span>
                {" "}
                <span className={y.en_retard ? "font-bold text-ton-erreur" : y.etape === "filed" ? "text-ton-succes" : "text-encre-douce"}>
                  {y.en_retard && <span className="sr-only">En retard : </span>}
                  {y.texte}
                </span>
              </Lien>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
}

// ── Le registre UBO ──────────────────────────────────────────────────────────

function Ubo({ g, annoncer }: { g: Tenue; annoncer: (t: string) => void }) {
  const client = useQueryClient();
  const uid = useId();
  const [date, setDate] = useState(aujourdhui());
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<string | null>(null);
  const [nbRefus, setNbRefus] = useState(0);
  const champDate = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (nbRefus) champDate.current?.focus();
  }, [nbRefus]);

  const inscrire = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const frais = await confirmerUbo(g.structure.id, date);
      client.setQueriesData<DonneesGouvernance>({ queryKey: ["administratif", "gouvernance"] }, (x) => (x && x.structure?.id === frais.structure?.id ? frais : x));
      void client.invalidateQueries({ queryKey: ["administratif"] });
      annoncer("Confirmation du registre UBO inscrite.");
    } catch (x) {
      setErreur(messageRefus(refusDe(x), "La confirmation n'a pas pu être inscrite. Réessaie."));
      setNbRefus((n) => n + 1);
    } finally {
      setEnvoi(false);
    }
  };

  const ok = g.ubo.statut === "ok";
  return (
    <section aria-labelledby="gouv-ubo" className="flex flex-col gap-3" data-testid="ubo" data-statut={g.ubo.statut}>
      <h2 id="gouv-ubo" className="m-0 text-lg font-black text-encre">
        Registre UBO
      </h2>
      <div className={`${carte} flex flex-col gap-4 p-4 lg:flex-row lg:items-start lg:justify-between`}>
        <div className="max-w-2xl">
          <p className={`m-0 text-sm font-bold ${ok ? "text-ton-succes" : "text-ton-erreur"}`} data-testid="ubo-texte">
            {g.ubo.texte}
          </p>
          <p className="m-0 mt-1 text-sm text-texte-discret">
            Les bénéficiaires effectifs d'une ASBL sont ses administrateurs et ses représentants. Le registre se confirme chaque année sur MyMinfin et se met à jour dans
            le mois de tout changement au conseil.
          </p>
        </div>
        {g.admin && (
          <form onSubmit={(e) => void inscrire(e)} noValidate aria-label="Inscrire la confirmation UBO" className="flex flex-col gap-2">
            <div className="flex flex-wrap items-end gap-2">
              <label className={etiquette}>
                Confirmé le
                <input
                  ref={champDate}
                  type="date"
                  required
                  value={date}
                  onChange={(e) => setDate(e.target.value)}
                  aria-invalid={erreur ? true : undefined}
                  aria-describedby={`${uid}-erreur`}
                  className={`${champ} border-filet-champ`}
                />
              </label>
              <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} whitespace-nowrap bg-encre text-white aria-disabled:opacity-60`}>
                {envoi ? "Inscription…" : "Inscrire la confirmation"}
              </button>
            </div>
            <p id={`${uid}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte empty:hidden">
              {erreur ?? ""}
            </p>
          </form>
        )}
      </div>
    </section>
  );
}

// ── Le registre des membres ──────────────────────────────────────────────────

function Registre({ g }: { g: Tenue }) {
  const manque = g.registre.sans_domicile;
  return (
    <section aria-labelledby="gouv-registre" className="flex flex-col gap-3" data-testid="registre">
      <h2 id="gouv-registre" className="m-0 text-lg font-black text-encre">
        Registre des membres
      </h2>
      <div className={`${carte} flex flex-col gap-3 p-4`}>
        <div className="flex flex-col gap-3 lg:flex-row lg:items-start lg:justify-between">
          <div className="max-w-2xl">
            <p className="m-0 text-sm font-bold text-encre">{effectifs(g.registre.effectifs)}</p>
            <p className="m-0 mt-1 text-sm text-texte-discret">
              Les membres effectifs avec leur domicile, leur date d'admission et, s'ils sont sortis, la décision et sa date. Le registre se tient au siège et se montre à
              tout membre qui le demande.
            </p>
          </div>
          <a href={g.registre.pdf} className={`${bouton} self-start whitespace-nowrap bg-encre text-white hover:bg-encre-douce`} data-testid="registre-pdf">
            Registre des membres (PDF)
          </a>
        </div>
        {manque.length > 0 && (
          <div className="border-t border-encre/7 pt-3" data-testid="sans-domicile">
            <p className="m-0 text-sm font-bold text-ton-erreur" id="gouv-sans-domicile">
              {sansDomicile(manque.length)}
            </p>
            <ul className="m-0 flex list-none flex-wrap gap-x-3 p-0 text-sm" aria-labelledby="gouv-sans-domicile">
              {manque.map((r) => (
                <li key={r.id}>
                  <Lien url={r.url} className={`inline-flex min-h-11 items-center font-bold text-[var(--color-pole-heroes)] underline ${focus}`}>
                    {r.nom}
                  </Lien>
                </li>
              ))}
            </ul>
          </div>
        )}
      </div>
    </section>
  );
}

// ── Le tiroir : inscrire ou corriger un mandat ───────────────────────────────

function TiroirMandat({
  mandat,
  g,
  onFermer,
  annoncer,
  onFini,
  onSupprime,
  retour,
}: {
  mandat: Mandat | null;
  g: Tenue;
  onFermer: () => void;
  annoncer: (texte: string) => void;
  onFini: (id: number | null) => void;
  onSupprime: (id: number) => void;
  retour: () => HTMLElement | null;
}) {
  const client = useQueryClient();
  const titreId = useId();
  const uid = useId();
  const options = g.options!;
  const [v, setV] = useState<SaisieMandat>({
    structure_id: String(g.structure.id),
    member_id: mandat?.member_id ? String(mandat.member_id) : "",
    full_name: mandat?.full_name ?? "",
    role: mandat?.role.cle ?? options.roles[0]?.cle ?? "",
    starts_on: mandat?.starts_on ?? aujourdhui(),
    ends_on: mandat?.ends_on ?? "",
    appointed_by_assembly_id: mandat?.appointed_by_assembly_id ? String(mandat.appointed_by_assembly_id) : "",
    published_on: mandat?.published_on ?? "",
    ended_on: mandat?.ended_on ?? "",
    notes: mandat?.notes ?? "",
  });
  const libelleDe = (liste: Option[], cle: string) => liste.find((o) => o.cle === cle)?.libelle ?? null;
  // Les AG proposées sont celles de la structure regardée ; un mandat d'une
  // autre structure se nomme depuis son écran.
  const assemblees = v.structure_id === String(g.structure.id) ? options.assemblees : [];
  const [envoi, setEnvoi] = useState(false);
  const [erreur, setErreur] = useState<{ texte: string; champs: Record<string, string[]> } | null>(null);
  const [confirmer, setConfirmer] = useState(false);
  const alerte = useRef<HTMLParagraphElement>(null);
  const titre = useTitreFiche();
  const declencheur = useRef<HTMLButtonElement>(null);
  const [nbRefus, setNbRefus] = useState(0);
  useEffect(() => {
    if (nbRefus) alerte.current?.focus();
  }, [nbRefus]);
  const [rendreFocus, setRendreFocus] = useState(0);
  useEffect(() => {
    if (rendreFocus) declencheur.current?.focus();
  }, [rendreFocus]);

  const relire = () => Promise.all([client.invalidateQueries({ queryKey: ["administratif", "gouvernance"] }), client.invalidateQueries({ queryKey: ["administratif", "accueil"] })]);
  const refus = (e: unknown, defaut: string) => {
    const r = refusDe(e);
    setErreur({ texte: messageRefus(r, defaut), champs: r.champs ?? {} });
    setNbRefus((n) => n + 1);
  };
  const nom = () => v.full_name.trim() || libelleDe(options.membres, v.member_id) || mandat?.full_name || "";

  const enregistrer = async (e: FormEvent) => {
    e.preventDefault();
    if (envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      const r = await enregistrerMandat(mandat?.id ?? null, v);
      await relire();
      annoncer(mandat ? `Mandat de ${nom()} mis à jour.` : `Mandat de ${nom()} inscrit.`);
      onFini(r.id);
    } catch (x) {
      refus(x, "Le mandat n'a pas pu être enregistré. Réessaie.");
    } finally {
      setEnvoi(false);
    }
  };

  const supprimer = async () => {
    if (!mandat || envoi) return;
    setEnvoi(true);
    setErreur(null);
    try {
      await supprimerMandat(mandat.id);
      client.setQueriesData<DonneesGouvernance>({ queryKey: ["administratif", "gouvernance"] }, (x) =>
        x
          ? {
              ...x,
              conseil: { en_fonction: x.conseil.en_fonction.filter((m) => m.id !== mandat.id), termines: x.conseil.termines.filter((m) => m.id !== mandat.id) },
            }
          : x,
      );
      void relire();
      annoncer(`Mandat de ${mandat.full_name} supprimé.`);
      onSupprime(mandat.id);
    } catch (x) {
      refus(x, "Le mandat n'a pas pu être supprimé. Réessaie.");
      setEnvoi(false);
    }
  };

  const invalide = (...cles: string[]) =>
    cles.some((c) => erreur?.champs[c]?.length) ? { "aria-invalid": true as const, "aria-describedby": `${titreId}-erreur` } : {};
  const aide = (id: string, ...cles: string[]) => {
    const err = cles.some((c) => erreur?.champs[c]?.length);
    return { "aria-invalid": err || undefined, "aria-describedby": err ? `${titreId}-erreur ${uid}-${id}` : `${uid}-${id}` };
  };

  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={retour}>
      <article className="flex flex-col" data-testid="fiche-mandat">
        <header className="sticky top-0 z-10 border-b border-encre/7 bg-white px-6 pb-4 pt-[max(1rem,env(safe-area-inset-top))]">
          <div className="flex justify-end">
            <Fermer onFermer={onFermer} />
          </div>
          <h2 id={titreId} ref={titre} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            {mandat ? `Modifier le mandat de ${mandat.full_name}` : "Inscrire un mandat"}
          </h2>
          {erreur && (
            <p id={`${titreId}-erreur`} ref={alerte} role="alert" tabIndex={-1} className="m-0 mt-2 text-sm font-bold text-alerte focus:outline-none">
              {erreur.texte}
            </p>
          )}
        </header>
        <div className="flex flex-col gap-6 px-6 pb-[max(2rem,env(safe-area-inset-bottom))] pt-5">
          <form onSubmit={(e) => void enregistrer(e)} noValidate aria-label={mandat ? "Modifier le mandat" : "Inscrire le mandat"} className="flex flex-col gap-4">
            <div className="grid gap-3 sm:grid-cols-2">
              <div className={`${etiquette} min-w-0`}>
                <span id={`${uid}-membre`}>Membre</span>
                <ChoixCherche
                  etiquette="Membre"
                  valeur={v.member_id}
                  libelle={libelleDe(options.membres, v.member_id)}
                  chercher={chercheur(options.membres)}
                  vide="Pas un membre inscrit ici"
                  onChoisir={(cle) => setV({ ...v, member_id: cle })}
                  invalide={Boolean(erreur?.champs.member?.length)}
                  decritPar={erreur?.champs.member?.length ? `${titreId}-erreur` : undefined}
                  testId="mandat-membre"
                />
              </div>
              <label className={etiquette}>
                Nom complet
                <input
                  value={v.full_name}
                  onChange={(e) => setV({ ...v, full_name: e.target.value })}
                  placeholder="Repris du membre s'il est vide"
                  autoComplete="off"
                  className={`${champ} border-filet-champ`}
                  {...invalide("full_name")}
                />
              </label>
              <label className={etiquette}>
                Fonction
                <select value={v.role} onChange={(e) => setV({ ...v, role: e.target.value })} className={`${champ} border-filet-champ`} {...invalide("role")}>
                  {options.roles.map((o) => (
                    <option key={o.cle} value={o.cle}>
                      {o.libelle}
                    </option>
                  ))}
                </select>
              </label>
              {options.structures.length > 1 && (
                <label className={etiquette}>
                  Structure
                  <select
                    value={v.structure_id}
                    onChange={(e) => setV({ ...v, structure_id: e.target.value, appointed_by_assembly_id: "" })}
                    className={`${champ} border-filet-champ`}
                    {...invalide("structure")}
                  >
                    {options.structures.map((o) => (
                      <option key={o.cle} value={o.cle}>
                        {o.libelle}
                      </option>
                    ))}
                  </select>
                </label>
              )}
              <label className={etiquette}>
                Début du mandat
                <input type="date" required value={v.starts_on} onChange={(e) => setV({ ...v, starts_on: e.target.value })} className={`${champ} border-filet-champ`} {...invalide("starts_on")} />
              </label>
              <div className="flex flex-col gap-1">
                <label className={etiquette}>
                  Fin prévue
                  <input type="date" value={v.ends_on} onChange={(e) => setV({ ...v, ends_on: e.target.value })} className={`${champ} border-filet-champ`} {...aide("fin", "ends_on")} />
                </label>
                <span id={`${uid}-fin`} className="text-sm text-texte-discret">
                  Selon les statuts ou la décision de l'AG. Vide pour une durée indéterminée.
                </span>
              </div>
              <div className={`${etiquette} min-w-0`}>
                <span>Nommé·e par l'AG</span>
                <ChoixCherche
                  etiquette="Nommé·e par l'AG"
                  valeur={v.appointed_by_assembly_id}
                  libelle={libelleDe(assemblees, v.appointed_by_assembly_id)}
                  chercher={chercheur(assemblees)}
                  vide="Pas de décision d'AG (cooptation…)"
                  onChoisir={(cle) => setV({ ...v, appointed_by_assembly_id: cle })}
                  invalide={Boolean(erreur?.champs.appointed_by_assembly?.length)}
                  decritPar={erreur?.champs.appointed_by_assembly?.length ? `${titreId}-erreur` : undefined}
                  testId="mandat-assemblee"
                />
              </div>
              <div className="flex flex-col gap-1">
                <label className={etiquette}>
                  Publié au Moniteur belge le
                  <input
                    type="date"
                    value={v.published_on}
                    onChange={(e) => setV({ ...v, published_on: e.target.value })}
                    className={`${champ} border-filet-champ`}
                    {...aide("publie", "published_on")}
                  />
                </label>
                <span id={`${uid}-publie`} className="text-sm text-texte-discret">
                  Date de publication aux annexes. Vide tant que ce n'est pas fait.
                </span>
              </div>
              <div className="flex flex-col gap-1">
                <label className={etiquette}>
                  Fin effective
                  <input type="date" value={v.ended_on} onChange={(e) => setV({ ...v, ended_on: e.target.value })} className={`${champ} border-filet-champ`} {...aide("finie", "ended_on")} />
                </label>
                <span id={`${uid}-finie`} className="text-sm text-texte-discret">
                  Démission, révocation ou fin anticipée. Le mandat passe alors dans l'historique.
                </span>
              </div>
              <label className={`${etiquette} sm:col-span-2`}>
                Notes
                <textarea value={v.notes} onChange={(e) => setV({ ...v, notes: e.target.value })} rows={2} className={`${champ} border-filet-champ py-2`} />
              </label>
            </div>
            <div className="flex flex-wrap gap-2">
              <button type="submit" aria-disabled={envoi || undefined} className={`${bouton} bg-encre text-white aria-disabled:opacity-60`}>
                {envoi ? "Enregistrement…" : "Enregistrer le mandat"}
              </button>
              <button type="button" onClick={onFermer} className={secondaire}>
                Annuler
              </button>
            </div>
          </form>

          {mandat && (
            <section aria-labelledby={`${uid}-suppression`} className="flex flex-col gap-2 border-t border-encre/7 pt-4">
              <h3 id={`${uid}-suppression`} className="m-0 text-sm font-black text-encre">
                Supprimer ce mandat
              </h3>
              <p className="m-0 text-sm text-encre-douce" id={`${uid}-suppression-aide`}>
                Seulement pour une erreur de saisie. Un mandat qui prend fin garde sa trace : indique plutôt sa fin effective.
              </p>
              {confirmer ? (
                <Confirmation
                  texte={`Supprimer le mandat de ${mandat.full_name} ? Il disparaîtra de l'historique du conseil.`}
                  libelle="Supprimer le mandat"
                  envoi={envoi}
                  onAnnuler={() => {
                    setConfirmer(false);
                    setRendreFocus((n) => n + 1);
                  }}
                  onConfirmer={() => void supprimer()}
                />
              ) : (
                <div>
                  <button
                    ref={declencheur}
                    type="button"
                    aria-describedby={`${uid}-suppression-aide`}
                    onClick={() => {
                      setErreur(null);
                      setConfirmer(true);
                    }}
                    className={`${secondaire} text-ton-erreur`}
                  >
                    Supprimer ce mandat
                  </button>
                </div>
              )}
            </section>
          )}
        </div>
      </article>
    </Tiroir>
  );
}

function Confirmation({ texte, libelle, envoi, onAnnuler, onConfirmer }: { texte: string; libelle: string; envoi: boolean; onAnnuler: () => void; onConfirmer: () => void }) {
  const ref = useRef<HTMLButtonElement>(null);
  useEffect(() => ref.current?.focus(), []);
  return (
    <div role="group" aria-label={libelle} className="flex flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/60 p-3">
      <p className="m-0 text-sm text-encre-douce">{texte}</p>
      <div className="flex flex-wrap gap-2">
        <button ref={ref} type="button" aria-disabled={envoi || undefined} onClick={() => !envoi && onConfirmer()} className={`${bouton} border-2 border-alerte bg-white text-alerte aria-disabled:opacity-60`}>
          {envoi ? "Envoi…" : libelle}
        </button>
        <button type="button" onClick={onAnnuler} className={secondaire}>
          Annuler
        </button>
      </div>
    </div>
  );
}
