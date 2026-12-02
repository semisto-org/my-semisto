import { useEffect, useId, useRef, useState, type FormEvent, type ReactNode } from "react";
import { useParams } from "react-router";
import { useGestePrix, usePrix, type AutreTarif, type ChampsTarif, type GestePrix, type PagePrix } from "../../api/academyPrix";
import { ApiError } from "../../api/client";
import { EnteteSession, Lien } from "./EnteteSession";
import { FilSession } from "./Presences";

// Le « Prix » d'une session Academy, d'après la section « Prix » de l'écran v1
// `/projects/:id/training/edit` : le prix de base (le premier tarif de la
// session, celui que facturent l'inscription publique, le dû et les codes
// promo), son acompte, la TVA et l'intitulé lu sur le formulaire d'inscription,
// puis les autres tarifs (enfant, bourse…). Chaque formulaire s'enregistre à son
// bouton. Les packs et le calcul du prix se règlent encore sur l'écran v1.

const focus = "focus-visible:outline-2 focus-visible:outline-brand-600";
const bouton = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold no-underline ${focus}`;
const principal = `${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaire = `${bouton} border border-loam-900/20 bg-white text-loam-900 aria-disabled:cursor-wait aria-disabled:opacity-70`;
const danger = `${bouton} bg-danger-700 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const discret = `${bouton} text-danger-700 hover:bg-danger-50 aria-disabled:cursor-wait aria-disabled:opacity-70`;
const carte = "rounded-[22px] bg-white p-5 shadow-[0_1px_2px_rgba(26,26,26,.04),0_8px_24px_rgba(43,40,64,.06)]";
const etiquette = "flex min-w-0 flex-col gap-1 text-xs font-bold text-loam-600";
const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] font-normal text-loam-900 ${focus}`;
const aide = "m-0 text-xs font-normal text-loam-600";
const lien = `inline-flex min-h-11 items-center font-bold text-brand-700 underline ${focus}`;

// Ce que la v1 dit après chaque geste (`flash.academio_activities`, `flash.participant_categories`).
const MIS_A_JOUR = "Activité mise à jour.";
const AJOUTE = "Catégorie ajoutée.";
const TARIF_A_JOUR = "Tarif mis à jour.";

export function messageEchec(e: unknown): string {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu ne fais que lire cette session : son prix ne se change pas d'ici.";
    const erreur = (e.details as { error?: { message?: string; messages?: string[] } }).error;
    if (e.code === "tariff_not_removable" && erreur?.message) return erreur.message;
    if (e.code === "invalid") {
      const messages = erreur?.messages ?? [];
      return messages.length ? `Pas enregistré : ${messages.join(", ")}.` : "Pas enregistré : un champ n'est pas valide.";
    }
    if (e.status === 404) return "Ce tarif est introuvable, ou tu n'y as pas accès.";
  }
  return "Ça n'a pas marché. Réessaie dans un instant.";
}

// Des centimes au champ : « 250 », « 260.5 » ; rien pour zéro (vide = 0 à l'enregistrement).
const versChamp = (cents: number) => (cents ? String(cents / 100) : "");

export function Prix() {
  const { id } = useParams();
  const page = usePrix(id);
  const introuvable = page.error instanceof ApiError && (page.error.status === 404 || page.error.status === 403);

  return (
    <div className="flex max-w-[1280px] flex-col gap-6 pb-10">
      <FilSession id={id} nom={page.data?.entete.session.nom} page="Prix" parent={{ libelle: "Réglages", vers: `/academy/sessions/${id}/reglages` }} />
      {page.isPending && page.fetchStatus !== "idle" ? (
        <p role="status" className="m-0 text-loam-500">
          Chargement du prix…
        </p>
      ) : introuvable || !page.data ? (
        page.isError && !introuvable ? (
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger le prix.</p>
            <button type="button" onClick={() => void page.refetch()} className={`${bouton} bg-brand-600 text-white`}>
              Réessayer
            </button>
          </div>
        ) : (
          <p className="m-0 text-loam-700">Cette session est introuvable, ou tu n'y as pas accès.</p>
        )
      ) : (
        <>
          <EnteteSession entete={page.data.entete} actif="reglages/prix" />
          <Contenu page={page.data} />
        </>
      )}
    </div>
  );
}

// `cle` : où dire la réponse (un bloc, ou la ligne d'un tarif) ; `retour` : l'id
// à focaliser si le focus s'est perdu (le bouton du geste a disparu).
type Agir = (g: GestePrix, succes: string | ((reponse: unknown) => string), cle: string, retour: string, apres?: () => void) => void;
type Echo = { cle: string; message: string } | null;

function Contenu({ page }: { page: PagePrix }) {
  const geste = useGestePrix(page);
  const [erreur, setErreur] = useState<Echo>(null);
  const [fait, setFait] = useState<Echo>(null);
  const minuteur = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  useEffect(() => () => clearTimeout(minuteur.current), []);

  // La relecture rendue, le focus perdu (un bouton disparu) revient à sa cible.
  const cible = useRef<string | null>(null);
  const [tour, setTour] = useState(0);
  useEffect(() => {
    const c = cible.current;
    if (!c) return;
    const actif = document.activeElement;
    if (!actif || actif === document.body || !actif.isConnected) document.getElementById(c)?.focus();
    cible.current = null;
  }, [page, tour]);

  // Vidée puis reposée : la même phrase deux fois de suite s'annonce encore.
  const confirmer = (cle: string, message: string) => {
    setFait(null);
    clearTimeout(minuteur.current);
    minuteur.current = setTimeout(() => setFait({ cle, message }), 50);
  };

  const agir: Agir = (g, succes, cle, retour, apres) => {
    if (geste.isPending) return;
    setErreur(null);
    geste.mutate(g, {
      onSuccess: (reponse) => {
        apres?.();
        confirmer(cle, typeof succes === "string" ? succes : succes(reponse));
        cible.current = retour;
        setTour((t) => t + 1);
      },
      onError: (e) => {
        setFait(null);
        setErreur({ cle, message: messageEchec(e) });
        const actif = document.activeElement;
        if (!actif || actif === document.body || !actif.isConnected) document.getElementById(retour)?.focus();
      },
    });
  };
  const occupe = geste.isPending;
  const echos = (cle: string) => ({ refus: erreur?.cle === cle ? erreur.message : null, ok: fait?.cle === cle ? fait.message : "" });

  return (
    <section aria-label="Prix de la session" className="flex min-w-0 flex-col gap-6">
      <BlocPrix page={page} occupe={occupe} agir={agir} {...echos("prix")} />
      <BlocAutres page={page} occupe={occupe} agir={agir} echos={echos} />
      <div className="grid gap-6 lg:grid-cols-2">
        <Bloc id="prix-packs" titre="Packs d'inscription">
          <p className="m-0 text-loam-700">{page.packs === 0 ? "Aucun pack" : page.packs === 1 ? "1 pack" : `${page.packs} packs`}</p>
          <p className="m-0">
            <Lien url={page.packs_url} className={lien}>
              Régler les packs
            </Lien>
          </p>
        </Bloc>
        <Bloc id="prix-calcul" titre="Calcul du prix">
          <p className="m-0">
            <Lien url={page.calcul_url} className={lien}>
              Calculer le prix depuis les coûts
            </Lien>
          </p>
        </Bloc>
      </div>
    </section>
  );
}

function Bloc({ id, titre, enTete, children }: { id: string; titre: string; enTete?: ReactNode; children: ReactNode }) {
  return (
    <section aria-labelledby={id} className={`${carte} flex min-w-0 flex-col gap-4`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id={id} tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
          {titre}
        </h2>
        {enTete}
      </div>
      {children}
    </section>
  );
}

// Le refus d'un geste, près de son bouton.
function Refus({ message }: { message: string | null }) {
  if (!message) return null;
  return (
    <p role="alert" className="m-0 text-sm font-semibold text-danger-700">
      {message}
    </p>
  );
}

// La réponse d'un geste réussi, près de son bouton. Toujours rendue, vide au repos,
// pour qu'un lecteur d'écran l'annonce quand elle se remplit.
function Fait({ message }: { message: string }) {
  return (
    <p role="status" className="m-0 text-sm font-semibold text-feuille-700 empty:hidden">
      {message}
    </p>
  );
}

function BlocPrix({ page, occupe, agir, refus, ok }: { page: PagePrix; occupe: boolean; agir: Agir; refus: string | null; ok: string }) {
  const [prix, setPrix] = useState(versChamp(page.base?.prix_cents ?? 0));
  const [acompte, setAcompte] = useState(versChamp(page.base?.acompte_cents ?? 0));
  const [tva, setTva] = useState(page.tva ? String(page.tva) : "");
  const [libelle, setLibelle] = useState(page.base?.libelle ?? "");
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (occupe) return;
    agir(
      { geste: "prix", champs: { price_euros: prix, deposit_euros: acompte, vat_rate: tva, price_label: libelle.trim() } },
      MIS_A_JOUR,
      "prix",
      "prix-base",
    );
  };
  return (
    <Bloc id="prix-base" titre="Prix">
      {!page.base && <p className="m-0 text-loam-700">Pas encore de prix</p>}
      <form onSubmit={envoyer} className="grid gap-3 sm:grid-cols-3">
        <label className={etiquette}>
          Prix (€)
          <input type="number" inputMode="decimal" step="0.01" min="0" value={prix} onChange={(e) => setPrix(e.target.value)} className={champ} />
        </label>
        {/* L'aide hors du label : le nom du champ reste « Acompte (€) », l'aide le décrit. */}
        <div className="flex min-w-0 flex-col gap-1">
          <label className={etiquette}>
            Acompte (€)
            <input type="number" inputMode="decimal" step="0.01" min="0" value={acompte} onChange={(e) => setAcompte(e.target.value)} aria-describedby="prix-acompte-aide" className={champ} />
          </label>
          <p id="prix-acompte-aide" className={aide}>
            Vide = paiement intégral à l'inscription.
          </p>
        </div>
        <label className={etiquette}>
          Taux de TVA (%)
          <input type="number" inputMode="decimal" step="0.01" min="0" value={tva} onChange={(e) => setTva(e.target.value)} className={champ} />
        </label>
        <div className="flex min-w-0 flex-col gap-1 sm:col-span-2">
          <label className={etiquette}>
            Intitulé sur le formulaire d'inscription
            <input value={libelle} onChange={(e) => setLibelle(e.target.value)} placeholder={page.libelle_defaut} aria-describedby="prix-libelle-aide" className={champ} />
          </label>
          <p id="prix-libelle-aide" className={aide}>
            Ce que lit la personne qui s'inscrit, à côté du prix.
          </p>
        </div>
        <div className="flex flex-col gap-2 sm:col-span-3">
          <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
            <button type="submit" aria-disabled={occupe} className={principal}>
              Enregistrer le prix
            </button>
            <Fait message={ok} />
          </div>
          <Refus message={refus} />
        </div>
      </form>
    </Bloc>
  );
}

function BlocAutres({ page, occupe, agir, echos }: { page: PagePrix; occupe: boolean; agir: Agir; echos: (cle: string) => { refus: string | null; ok: string } }) {
  const [ouvert, setOuvert] = useState(false);
  const ajout = echos("ajout");
  const suppression = echos("autres");
  return (
    <Bloc
      id="prix-autres"
      titre="Autres tarifs"
      enTete={
        page.base && (
          <button
            id="prix-ajouter"
            type="button"
            aria-expanded={ouvert}
            aria-controls="prix-nouveau"
            onClick={() => setOuvert((o) => !o)}
            className={secondaire}
          >
            Ajouter un tarif
          </button>
        )
      }
    >
      <p className={aide}>Rarement utile : un tarif enfant, une bourse… Le quota limite les places à ce tarif.</p>
      <Fait message={ajout.ok || suppression.ok} />
      <Refus message={suppression.refus} />
      {page.base && ouvert && (
        <div id="prix-nouveau">
          <FormTarif
            occupe={occupe}
            libelleBouton="Ajouter le tarif"
            refus={ajout.refus}
            onEnvoyer={(champs) => agir({ geste: "ajouter", champs }, AJOUTE, "ajout", "prix-ajouter", () => setOuvert(false))}
            onAnnuler={() => {
              setOuvert(false);
              document.getElementById("prix-ajouter")?.focus();
            }}
          />
        </div>
      )}
      {page.autres_tarifs.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-3 p-0">
          {page.autres_tarifs.map((t) => (
            <LigneTarif key={t.id} tarif={t} occupe={occupe} agir={agir} echos={echos(`tarif-${t.id}`)} />
          ))}
        </ul>
      )}
    </Bloc>
  );
}

function FormTarif({
  tarif,
  occupe,
  libelleBouton,
  refus,
  ok = "",
  onEnvoyer,
  onAnnuler,
  apresBouton,
}: {
  tarif?: AutreTarif;
  occupe: boolean;
  libelleBouton: string;
  refus: string | null;
  ok?: string;
  onEnvoyer: (champs: ChampsTarif) => void;
  onAnnuler?: () => void;
  apresBouton?: ReactNode;
}) {
  const [libelle, setLibelle] = useState(tarif?.libelle ?? "");
  const [prix, setPrix] = useState(versChamp(tarif?.prix_cents ?? 0));
  const [acompte, setAcompte] = useState(versChamp(tarif?.acompte_cents ?? 0));
  const [quota, setQuota] = useState(tarif?.quota != null ? String(tarif.quota) : "");
  const envoyer = (e: FormEvent) => {
    e.preventDefault();
    if (!occupe) onEnvoyer({ label: libelle.trim(), price_euros: prix, deposit_euros: acompte, quota });
  };
  return (
    <form onSubmit={envoyer} className="grid gap-3 sm:grid-cols-[minmax(0,2fr)_repeat(3,minmax(0,1fr))]">
      <label className={etiquette}>
        Intitulé
        <input value={libelle} onChange={(e) => setLibelle(e.target.value)} required placeholder={tarif ? undefined : "ex. Enfant"} className={champ} />
      </label>
      <label className={etiquette}>
        Prix (€)
        <input type="number" inputMode="decimal" step="0.01" min="0" value={prix} onChange={(e) => setPrix(e.target.value)} className={champ} />
      </label>
      <label className={etiquette}>
        Acompte (€)
        <input type="number" inputMode="decimal" step="0.01" min="0" value={acompte} onChange={(e) => setAcompte(e.target.value)} className={champ} />
      </label>
      <label className={etiquette}>
        Places max.
        <input type="number" inputMode="numeric" min="0" step="1" value={quota} onChange={(e) => setQuota(e.target.value)} placeholder="Illimité" className={champ} />
      </label>
      <div className="flex flex-col gap-2 sm:col-span-4">
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
          <button type="submit" aria-disabled={occupe} className={tarif ? secondaire : principal}>
            {libelleBouton}
          </button>
          {onAnnuler && (
            <button type="button" onClick={onAnnuler} className={`${bouton} text-loam-700 hover:bg-loam-100`}>
              Annuler
            </button>
          )}
          {apresBouton}
          <Fait message={ok} />
        </div>
        <Refus message={refus} />
      </div>
    </form>
  );
}

function LigneTarif({ tarif, occupe, agir, echos }: { tarif: AutreTarif; occupe: boolean; agir: Agir; echos: { refus: string | null; ok: string } }) {
  const [confirme, setConfirme] = useState(false);
  const question = useId();
  const declencheur = `prix-supprimer-${tarif.id}`;
  useEffect(() => {
    if (!confirme) return;
    const r = requestAnimationFrame(() => document.getElementById(question)?.focus());
    return () => cancelAnimationFrame(r);
  }, [confirme, question]);

  const supprimer = tarif.suppression ? (
    <p className="m-0 text-sm text-loam-600" data-testid="suppression-bloquee">
      {tarif.suppression}
    </p>
  ) : (
    !confirme && (
      <button id={declencheur} type="button" onClick={() => setConfirme(true)} aria-disabled={occupe} className={discret}>
        Supprimer
      </button>
    )
  );

  return (
    <li className="flex flex-col gap-3 rounded-xl border border-loam-200 p-3" aria-label={tarif.libelle}>
      <FormTarif
        tarif={tarif}
        occupe={occupe}
        libelleBouton="Enregistrer"
        refus={echos.refus}
        ok={echos.ok}
        onEnvoyer={(champs) => agir({ geste: "tarif", id: tarif.id, champs }, TARIF_A_JOUR, `tarif-${tarif.id}`, "prix-autres")}
        apresBouton={supprimer}
      />
      {confirme && (
        <div className="flex flex-wrap items-center gap-3 rounded-lg bg-danger-50 p-3">
          <p id={question} tabIndex={-1} className="m-0 min-w-0 text-sm font-semibold text-danger-700 outline-none">
            Supprimer le tarif « {tarif.libelle} » ? Il ira dans la corbeille du projet.
          </p>
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={occupe}
              onClick={() =>
                agir(
                  { geste: "supprimer", id: tarif.id },
                  (r) => (r as { message?: string }).message ?? `Tarif « ${tarif.libelle} » supprimé.`,
                  "autres",
                  "prix-autres",
                  () => setConfirme(false),
                )
              }
              className={danger}
            >
              Supprimer
            </button>
            <button
              type="button"
              onClick={() => {
                setConfirme(false);
                requestAnimationFrame(() => document.getElementById(declencheur)?.focus());
              }}
              className={`${bouton} text-loam-700 hover:bg-loam-100`}
            >
              Annuler
            </button>
          </div>
        </div>
      )}
    </li>
  );
}

