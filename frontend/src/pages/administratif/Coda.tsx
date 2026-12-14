import { useEffect, useRef, useState, type FormEvent, type RefObject } from "react";
import { Link, useNavigate, useSearchParams } from "react-router";
import { useQueryClient } from "@tanstack/react-query";
import { euros, messageRefus, refusDe } from "../../api/administratif";
import {
  apercuCoda,
  CODA_MAX,
  defaireCoda,
  importerCoda,
  texteExtrait,
  useCoda,
  useImportCoda,
  type Apercu,
  type Controle,
  type Extrait,
  type FicheImport,
  type VueCoda,
} from "../../api/administratifReglages";
import { carte, focus, Lien } from "../academy/CadreAcademy";
import { CadreAdministratif, useLentilleAdministratif } from "./CadreAdministratif";
import { avec, lien } from "./PiecesCommunes";
import {
  Annonce,
  boutonDanger,
  boutonPrincipal,
  boutonSecondaire,
  champ,
  etiquette,
  instant,
  periode,
  Section,
  useAnnonce,
  useErreur,
} from "./ReglagesCommuns";
import { useRetourFocus } from "./Structures";
import { Empty } from "../../ui/Empty";

// Administratif › Import CODA (v1 `administratio/coda_imports`) : déposer
// l'extrait que la banque exporte, voir ce qu'il ferait (rien n'est écrit),
// l'importer, relire un import et son contrôle de solde, le défaire. Le
// fichier est lu ici et son texte part vers My Semisto seulement : aucun
// autre appel.

const BASE = "/administratif/coda";

export function Coda() {
  const lentille = useLentilleAdministratif();
  const [params] = useSearchParams();
  const requete = useCoda(params, lentille === true);
  const brut = params.get("import");
  const id = brut && /^\d+$/.test(brut) ? Number(brut) : null;
  const { texte, annoncer } = useAnnonce();
  const retour = useRetourFocus("coda-historique", requete.data);

  return (
    <CadreAdministratif<VueCoda>
      titre="Import CODA"
      ecran="transactions"
      lentille={lentille}
      requete={requete}
      nonFiltre
      sousTitre={() => "Les extraits de la banque, versés dans le grand livre sans doublon."}
    >
      {(v) => (
        <div className="flex min-w-0 flex-col gap-8">
          <Annonce texte={texte} />
          {id !== null ? (
            <FicheImportCoda id={id} params={params} annoncer={annoncer} />
          ) : (
            <>
              <Depot vue={v} annoncer={annoncer} />
              <Historique vue={v} params={params} />
            </>
          )}
          {id === null && <RetourDepuisFiche retour={retour} />}
        </div>
      )}
    </CadreAdministratif>
  );
}

// Revenu d'une fiche : le focus va à son lien dans l'historique.
function RetourDepuisFiche({ retour }: { retour: (id: string) => void }) {
  const [params] = useSearchParams();
  const precedent = useRef<string | null>(null);
  const venu = params.get("depuis");
  useEffect(() => {
    if (venu && venu !== precedent.current) retour(`import-${venu}`);
    precedent.current = venu;
  }, [venu, retour]);
  return null;
}

function Depot({ vue, annoncer }: { vue: VueCoda; annoncer: (t: string) => void }) {
  const client = useQueryClient();
  const naviguer = useNavigate();
  const [params] = useSearchParams();
  const [compte, setCompte] = useState(vue.comptes[0]?.id ?? 0);
  const [fichier, setFichier] = useState<File | null>(null);
  const [envoi, setEnvoi] = useState(false);
  const [vu, setVu] = useState<{ apercu: Apercu; extrait: Extrait } | null>(null);
  const e = useErreur();
  const champFichier = useRef<HTMLInputElement>(null);
  const titreApercu = useRef<HTMLHeadingElement>(null);
  useEffect(() => {
    if (vu) titreApercu.current?.focus();
  }, [vu]);

  if (vue.comptes.length === 0)
    return (
      <Section titre="Importer un extrait" id="coda-depot">
        <p className={`${carte} m-0 p-4 text-sm text-encre-douce`} data-testid="sans-compte">
          Aucun compte bancaire dans Administratif. Crée d'abord le compte de la banque.
        </p>
      </Section>
    );

  const voir = async (ev: FormEvent) => {
    ev.preventDefault();
    if (envoi) return;
    if (!fichier) return e.poser("Choisis un fichier CODA.", { file: ["Choisis un fichier CODA."] });
    if (fichier.size > CODA_MAX)
      return e.poser("Ce fichier est trop lourd pour un extrait CODA (2 Mo au plus).", {
        file: ["Ce fichier est trop lourd pour un extrait CODA (2 Mo au plus)."],
      });
    setEnvoi(true);
    e.poser(null);
    try {
      const extrait = { cash_account_id: compte, content: await texteExtrait(fichier), filename: fichier.name };
      const apercu = await apercuCoda(extrait);
      setVu({ apercu, extrait });
    } catch (err) {
      e.poser(messageRefus(refusDe(err), "L'aperçu n'a pas abouti. Réessaie."), { file: [messageRefus(refusDe(err), "L'aperçu n'a pas abouti. Réessaie.")] });
    } finally {
      setEnvoi(false);
    }
  };

  const importer = () => {
    if (!vu || envoi) return;
    setEnvoi(true);
    e.poser(null);
    importerCoda(vu.extrait).then(
      (r) =>
        client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
          annoncer(r.message);
          naviguer(avec(BASE, params, { import: String(r.import_id), depuis: null }));
        }),
      (err) => {
        setEnvoi(false);
        e.poser(messageRefus(refusDe(err), "L'import n'a pas abouti. Réessaie."));
      },
    );
  };

  // Le formulaire revient vide : le fichier est à choisir à nouveau.
  const annuler = () => {
    setVu(null);
    setFichier(null);
    e.poser(null);
    requestAnimationFrame(() => champFichier.current?.focus());
  };

  return (
    <Section
      titre="Importer un extrait"
      id="coda-depot"
      aide="Le fichier .cod que la banque exporte. Un export qui en chevauche un autre ne crée aucun doublon ; un aperçu suit, rien n'est écrit avant de confirmer."
    >
      {!vu ? (
        <form onSubmit={voir} noValidate className={`${carte} flex flex-col gap-3 p-4`} aria-labelledby="coda-depot">
          <div className="grid gap-3 sm:grid-cols-2">
            <label className={etiquette}>
              Compte bancaire
              <select value={compte} onChange={(ev) => setCompte(Number(ev.target.value))} className={`${champ} border-filet-champ`}>
                {vue.comptes.map((c) => (
                  <option key={c.id} value={c.id}>
                    {c.iban ? `${c.nom} (${c.iban})` : c.nom}
                  </option>
                ))}
              </select>
            </label>
            <label className={etiquette}>
              Fichier CODA
              <input
                {...e.attributs("file")}
                ref={(el) => {
                  champFichier.current = el;
                  e.attributs("file").ref(el);
                }}
                type="file"
                accept=".cod,.coda,.txt,text/plain"
                onChange={(ev) => setFichier(ev.target.files?.[0] ?? null)}
                className={`${champ} border-filet-champ file:mr-3 file:rounded-lg file:border-0 file:bg-tuile-lavande file:px-3 file:py-2 file:text-sm file:font-bold file:text-loam-800`}
                data-testid="fichier"
              />
              {e.sous("file")}
            </label>
          </div>
          <div>
            <button type="submit" aria-disabled={envoi || undefined} className={boutonPrincipal}>
              {envoi ? "Lecture…" : "Voir l'aperçu"}
            </button>
          </div>
        </form>
      ) : (
        <div className={`${carte} flex flex-col gap-4 p-4`} data-testid="apercu">
          <div>
            <h3 ref={titreApercu} tabIndex={-1} className="m-0 text-base font-black text-encre focus:outline-none">
              Aperçu de l'import
            </h3>
            <p className="mb-0 mt-1 text-sm text-texte-discret">Rien n'est encore écrit. Vérifie, puis importe.</p>
          </div>
          <p className="m-0 text-sm text-encre">
            <strong>{vu.apercu.compte.nom}</strong>
            {[vu.apercu.iban, periode(vu.apercu.periode.du, vu.apercu.periode.au)].filter(Boolean).map((x) => ` · ${x}`)}
          </p>
          <p className="m-0 text-sm text-texte-discret">
            Ancien solde {soldeOuTiret(vu.apercu.soldes.ancien_cents)} · nouveau solde {soldeOuTiret(vu.apercu.soldes.nouveau_cents)}
          </p>
          {vu.apercu.iban_pose && <p className="m-0 text-sm text-encre-douce">Le compte n'a pas encore d'IBAN : il recevra {vu.apercu.iban}, celui du fichier.</p>}
          <dl className="m-0 grid grid-cols-2 gap-3 sm:grid-cols-4" data-testid="comptes-apercu">
            {(
              [
                ["create", "à créer"],
                ["adopt", "déjà saisis, reconnus"],
                ["skip", "déjà importés"],
                ["ignored", "versements Stripe écartés"],
              ] as const
            ).map(([cle, libelle]) => (
              <div key={cle} className="rounded-xl border border-encre/10 p-3">
                <dt className="text-xs text-texte-discret">{libelle}</dt>
                <dd className="m-0 text-2xl font-black tabular-nums text-encre">{vu.apercu.comptes[cle]}</dd>
              </div>
            ))}
          </dl>
          <Mouvements
            legende="Mouvements de l'extrait"
            lignes={vu.apercu.mouvements.map((m, i) => ({
              cle: i,
              date: m.date,
              contrepartie: m.contrepartie,
              memo: m.memo,
              montant: m.montant_cents,
              etat: m.libelle,
              url: null,
            }))}
          />
          {e.bloc}
          <div className="flex flex-wrap gap-2">
            <button type="button" aria-disabled={envoi || undefined} onClick={importer} className={boutonPrincipal}>
              {envoi
                ? "Import…"
                : vu.apercu.comptes.create === 0
                  ? "Rien à créer : enregistrer l'import"
                  : vu.apercu.comptes.create === 1
                    ? "Importer 1 mouvement"
                    : `Importer ${vu.apercu.comptes.create} mouvements`}
            </button>
            <button type="button" onClick={annuler} className={boutonSecondaire}>
              Annuler
            </button>
          </div>
        </div>
      )}
    </Section>
  );
}

const soldeOuTiret = (cents: number | null) => (cents === null ? <Empty /> : euros(cents));

function PastilleControle({ c }: { c: Controle | null }) {
  if (!c || c.etat === "inconnu") return <Empty label="pas de contrôle" className="text-texte-discret" />;
  return c.etat === "ok" ? (
    <span className="rounded-full bg-feuille-50 px-2 py-0.5 text-xs font-bold text-feuille-700">Tombe juste</span>
  ) : (
    <span className="rounded-full bg-tuile-rose px-2 py-0.5 text-xs font-bold text-ton-erreur">Écart {euros(c.ecart_cents ?? 0)}</span>
  );
}

function Historique({ vue, params }: { vue: VueCoda; params: URLSearchParams }) {
  return (
    <Section titre="Imports précédents" id="coda-historique" compte={vue.imports.length}>
      {vue.imports.length === 0 ? (
        <p className={`${carte} m-0 p-4 text-sm text-encre-douce`} data-testid="historique-vide">
          Aucun extrait importé pour l'instant.
        </p>
      ) : (
        <div className={`${carte} overflow-x-auto ${focus}`} tabIndex={0} role="region" aria-label="Imports précédents">
          <table className="w-full min-w-[40rem] text-sm" data-testid="historique">
            <caption className="sr-only">Imports précédents</caption>
            <thead>
              <tr className="border-b border-encre/7 text-left text-xs font-bold text-texte-discret">
                <th scope="col" className="px-4 py-2">
                  Importé le
                </th>
                <th scope="col" className="px-4 py-2">
                  Compte
                </th>
                <th scope="col" className="px-4 py-2">
                  Période
                </th>
                <th scope="col" className="px-4 py-2">
                  Résultat
                </th>
                <th scope="col" className="px-4 py-2">
                  Contrôle
                </th>
                <th scope="col" className="px-4 py-2">
                  Par
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-encre/7">
              {vue.imports.map((i) => (
                <tr key={i.id}>
                  <th scope="row" className="whitespace-nowrap px-4 py-1 text-left font-normal">
                    <Link
                      id={`import-${i.id}`}
                      to={avec(BASE, params, { import: String(i.id), depuis: null })}
                      className={`${lien} inline-flex min-h-11 items-center`}
                    >
                      {instant(i.quand)}
                      <span className="sr-only">{`, ${i.compte}`}</span>
                    </Link>
                    {i.defait && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">Défait</span>}
                  </th>
                  <td className="px-4 py-1 text-encre">{i.compte}</td>
                  <td className="whitespace-nowrap px-4 py-1 text-encre-douce">{periode(i.periode.du, i.periode.au)}</td>
                  <td className="px-4 py-1 text-encre-douce">{i.resultat}</td>
                  <td className="whitespace-nowrap px-4 py-1">{!i.defait && <PastilleControle c={i.controle} />}</td>
                  <td className="px-4 py-1 text-encre-douce">{i.par ?? <Empty />}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </Section>
  );
}

type LigneMvt = { cle: number; date: string; contrepartie: string | null; memo: string | null; montant: number; etat: string; url: string | null };

function Mouvements({ legende, lignes }: { legende: string; lignes: LigneMvt[] }) {
  return (
    <div className={`overflow-x-auto rounded-xl border border-encre/10 ${focus}`} tabIndex={0} role="region" aria-label={legende}>
      <table className="w-full min-w-[34rem] text-sm" data-testid="mouvements">
        <caption className="sr-only">{legende}</caption>
        <thead>
          <tr className="border-b border-encre/7 text-left text-xs font-bold text-texte-discret">
            <th scope="col" className="px-3 py-2">
              Date
            </th>
            <th scope="col" className="px-3 py-2">
              Tiers
            </th>
            <th scope="col" className="px-3 py-2 text-right">
              Montant
            </th>
            <th scope="col" className="px-3 py-2">
              Ce que l'import en fait
            </th>
          </tr>
        </thead>
        <tbody className="divide-y divide-encre/7">
          {lignes.map((m) => (
            <tr key={m.cle}>
              <td className="whitespace-nowrap px-3 py-2">{periode(m.date, null)}</td>
              <td className="px-3 py-2">
                {m.url ? (
                  <Lien url={m.url} className={`${lien} inline-flex min-h-11 items-center`}>
                    {m.contrepartie ?? "Sans tiers"}
                  </Lien>
                ) : (
                  <span className="font-bold text-encre">{m.contrepartie ?? "Sans tiers"}</span>
                )}
                {m.memo && <span className="block text-xs text-texte-discret">{m.memo}</span>}
              </td>
              <td className={`whitespace-nowrap px-3 py-2 text-right tabular-nums ${m.montant < 0 ? "text-ton-erreur" : "text-feuille-700"}`}>
                {euros(m.montant)}
              </td>
              <td className="px-3 py-2 text-encre-douce">{m.etat}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function FicheImportCoda({ id, params, annoncer }: { id: number; params: URLSearchParams; annoncer: (t: string) => void }) {
  const requete = useImportCoda(id);
  const titre = useRef<HTMLHeadingElement>(null);
  const charge = !!requete.data;
  useEffect(() => {
    if (charge) titre.current?.focus();
  }, [charge, id]);
  const retour = avec(BASE, params, { import: null, depuis: String(id) });

  if (requete.isError)
    return (
      <div role="alert" className={`${carte} flex flex-col gap-3 p-4`}>
        <p className="m-0 text-encre">Cet import n'existe pas, ou n'est pas de ce hub.</p>
        <Link to={retour} className={`${lien} inline-flex min-h-11 items-center`}>
          Tous les imports
        </Link>
      </div>
    );
  if (!requete.data)
    return (
      <p role="status" className="m-0 text-texte-discret">
        Chargement de l'import…
      </p>
    );
  const f = requete.data;
  return (
    <div className="flex min-w-0 flex-col gap-6" data-testid="fiche-import">
      <div>
        <Link to={retour} className={`${lien} inline-flex min-h-11 items-center text-sm`}>
          Tous les imports
        </Link>
      </div>
      <div className="grid gap-4 lg:grid-cols-2">
        <section className={`${carte} flex flex-col gap-1 p-4`} aria-labelledby="fiche-import-titre">
          <h2 id="fiche-import-titre" ref={titre} tabIndex={-1} className="m-0 text-lg font-black text-encre focus:outline-none">
            {[f.compte, f.fichier].filter(Boolean).join(" · ")}
          </h2>
          <p className="m-0 text-sm text-encre-douce">
            {periode(f.periode.du, f.periode.au)}
            {f.defait && <span className="ml-2 rounded-full bg-tuile-lavande px-2 py-0.5 text-xs text-encre-douce">Défait</span>}
          </p>
          <p className="m-0 text-sm text-texte-discret">
            Ancien solde {soldeOuTiret(f.soldes.ancien_cents)} · nouveau solde {soldeOuTiret(f.soldes.nouveau_cents)}
          </p>
          <p className="m-0 mt-2 text-sm text-encre">{f.resultat}</p>
          <p className="m-0 text-xs text-texte-discret">
            {[instant(f.quand), f.par].filter(Boolean).join(" · ")}
            {f.fichier_url && (
              <>
                {" · "}
                <a href={f.fichier_url} className={`${lien} inline-flex min-h-11 items-center`}>
                  Télécharger le fichier
                </a>
              </>
            )}
          </p>
        </section>
        {!f.defait && <ControleSolde f={f} />}
      </div>
      {!f.defait && <Defaire f={f} annoncer={annoncer} titre={titre} />}
      <section className="flex flex-col gap-3" aria-labelledby="fiche-import-mouvements">
        <h2 id="fiche-import-mouvements" className="m-0 text-lg font-black text-encre">
          Mouvements <span className="ml-1 text-sm font-bold text-texte-discret">{f.mouvements.length}</span>
        </h2>
        {f.mouvements.length > 0 ? (
          <Mouvements
            legende="Mouvements de cet import"
            lignes={f.mouvements.map((m) => ({
              cle: m.id,
              date: m.date,
              contrepartie: m.contrepartie,
              memo: m.memo,
              montant: m.montant_cents,
              etat: [m.cree ? "Créé" : "Reconnu", m.ecarte && "écarté", m.rapproche && "rapproché"].filter(Boolean).join(", "),
              url: m.url,
            }))}
          />
        ) : (
          <p className="m-0 text-sm text-encre-douce">{f.defait ? "Ses mouvements ont quitté le grand livre." : "Aucun mouvement."}</p>
        )}
      </section>
    </div>
  );
}

function ControleSolde({ f }: { f: FicheImport }) {
  const c = f.controle;
  const ok = c?.etat === "ok";
  return (
    <section
      className={`flex flex-col gap-1 rounded-[22px] border p-4 ${c?.etat === "ecart" ? "border-danger-500/40 bg-tuile-rose" : "border-feuille-200 bg-feuille-50"}`}
      aria-labelledby="fiche-import-controle"
      data-testid="controle"
    >
      <h2 id="fiche-import-controle" className="m-0 text-base font-black text-encre">
        Contrôle du solde
      </h2>
      {!c || c.etat === "inconnu" ? (
        <p className="m-0 text-sm text-encre-douce">L'extrait ne donne pas de nouveau solde : rien à comparer.</p>
      ) : ok ? (
        <p className="m-0 text-sm text-feuille-800">
          Le grand livre tombe juste : {soldeOuTiret(f.soldes.nouveau_cents)} au {periode(f.soldes.nouveau_le, null)}, comme la banque.
        </p>
      ) : (
        <>
          <p className="m-0 text-sm text-ton-erreur">
            Écart de {euros(c.ecart_cents ?? 0)} au {periode(f.soldes.nouveau_le, null)} : la banque dit {soldeOuTiret(f.soldes.nouveau_cents)}, le grand livre{" "}
            {soldeOuTiret(c.grand_livre_cents)}.
          </p>
          <p className="m-0 text-xs text-encre-douce">
            Un mouvement manque ou est en trop dans le grand livre avant cette date : un extrait précédent non importé, ou une saisie en double.
          </p>
        </>
      )}
    </section>
  );
}

function Defaire({ f, annoncer, titre }: { f: FicheImport; annoncer: (t: string) => void; titre: RefObject<HTMLHeadingElement | null> }) {
  const client = useQueryClient();
  const [ouvert, setOuvert] = useState(false);
  const [envoi, setEnvoi] = useState(false);
  const e = useErreur();
  const ouvrir = useRef<HTMLButtonElement>(null);
  const confirmer = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (ouvert) confirmer.current?.focus();
  }, [ouvert]);

  if (f.bloquants > 0)
    return (
      <p className="m-0 text-sm text-encre-douce" data-testid="defaire-bloque">
        {f.bloquants === 1
          ? "1 mouvement créé par cet import est déjà rapproché : défais d'abord ce rapprochement."
          : `${f.bloquants} mouvements créés par cet import sont déjà rapprochés : défais d'abord ces rapprochements.`}
      </p>
    );
  if (!ouvert)
    return (
      <div>
        <button
          ref={ouvrir}
          type="button"
          onClick={() => setOuvert(true)}
          className={`inline-flex min-h-11 items-center rounded-full border border-danger-500/40 bg-white px-4 text-sm font-bold text-ton-erreur ${focus}`}
        >
          Défaire cet import
        </button>
      </div>
    );
  return (
    <div className="flex flex-col gap-2 rounded-xl border border-danger-500/30 bg-tuile-rose p-3">
      <p className="m-0 text-sm text-encre">
        Défaire cet import ? {f.cree === 1 ? "Le mouvement qu'il a créé est retiré" : `Les ${f.cree} mouvements qu'il a créés sont retirés`} du grand livre
        (avec le motif au journal), les mouvements reconnus restent.
      </p>
      {e.bloc}
      <div className="flex flex-wrap gap-2">
        <button
          ref={confirmer}
          type="button"
          aria-disabled={envoi || undefined}
          onClick={() => {
            if (envoi) return;
            setEnvoi(true);
            defaireCoda(f.id).then(
              (r) =>
                client.invalidateQueries({ queryKey: ["administratif"] }).then(() => {
                  annoncer(r.message);
                  titre.current?.focus();
                }),
              (err) => {
                setEnvoi(false);
                e.poser(messageRefus(refusDe(err), "L'import n'a pas pu être défait. Réessaie."));
              },
            );
          }}
          className={boutonDanger}
        >
          {envoi ? "Annulation…" : "Défaire définitivement"}
        </button>
        <button
          type="button"
          onClick={() => {
            setOuvert(false);
            requestAnimationFrame(() => ouvrir.current?.focus());
          }}
          className={boutonSecondaire}
        >
          Annuler
        </button>
      </div>
    </div>
  );
}
