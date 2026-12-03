import { useRef } from "react";
import { Link, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useReportingDuProjet, type NaturePointage, type PointageDuProjet, type ReportingDuProjet } from "../../api/projectReporting";
import { ouvrirProjet } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { useFocusALArrivee } from "./annonceDArrivee";

// L'onglet « Reporting » d'un projet, d'après l'écran v1 (reporting/show) :
// les quatre tuiles d'heures (le total, puis le facturable dans le forfait, le
// hors forfait et le bénévole qui le composent), les recettes et dépenses de
// la compta, la section Academy d'une session, puis « Temps passé ». Lecture
// seulement : la saisie de temps reste sur l'écran v1, comme le rapport d'un
// projet de design (offre, facturé, encaissé), qui viendra plus tard.

const bouton = "inline-flex min-h-11 items-center justify-center rounded-lg px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-brand-600";
const pastille = "rounded-full px-2 py-0.5 text-xs font-bold";
const onglet =
  "inline-flex min-h-11 items-center border-b-2 px-3 text-[15px] font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-brand-600";
const lienSouligne = "font-bold underline focus-visible:outline-2 focus-visible:outline-brand-600";
const tuile = "flex flex-col-reverse gap-1 rounded-2xl border border-loam-200/50 bg-loam-50/70 p-5";
const intertitre = "m-0 text-sm font-semibold uppercase tracking-wide text-loam-500";

// Comme `number_with_precision(…, precision: 2, strip_insignificant_zeros: true)` en v1.
const heures = (h: number) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 2 }).format(h);
const euros = (cents: number) => new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100);
// Comme la v1 : jj/mm/aaaa.
const date = (iso: string | null) => (iso ? iso.split("-").reverse().join("/") : null);

// Les libellés de la v1, tels quels (#1242 : la ligne hors forfait reste facturable).
const NATURES: Record<NaturePointage, string> = {
  facturable: "facturable",
  hors_forfait: "Facturable · hors forfait",
  benevole: "bénévole",
};

export function Reporting() {
  const { id } = useParams();
  const projetId = Number(id);
  const valide = Number.isInteger(projetId) && projetId > 0;
  const requete = useReportingDuProjet(projetId);
  const titre = useRef<HTMLHeadingElement>(null);
  const donnees = requete.data;
  const introuvable = !valide || (!donnees && requete.error instanceof ApiError && [403, 404].includes(requete.error.status));
  // Le titre prend le focus à l'arrivée du reporting, et aussi quand il ne
  // vient pas (introuvable, ou erreur à réessayer) : jamais BODY.
  useFocusALArrivee(donnees ? donnees.projet.id : introuvable ? "introuvable" : requete.isError ? "erreur" : null, titre);

  return (
    <div className="flex max-w-[1120px] flex-col gap-6 pb-10">
      <header className="flex flex-col gap-2">
        <Link
          to="/projets"
          className="inline-flex min-h-11 w-fit items-center gap-1 text-sm font-bold text-brand-700 no-underline hover:underline focus-visible:outline-2 focus-visible:outline-brand-600"
        >
          <span aria-hidden="true">←</span>Projets
        </Link>
        {donnees && (
          <p className="m-0 flex items-center gap-2 text-xs font-semibold uppercase tracking-[0.13em] text-loam-500 [overflow-wrap:anywhere]">
            <span aria-hidden="true" className="h-2.5 w-2.5 flex-none rounded-full" style={{ background: donnees.projet.pole?.color ?? "#5b5781" }} />
            {donnees.projet.pole?.label ?? donnees.projet.kind}
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <h1
            ref={titre}
            tabIndex={-1}
            className="m-0 min-w-0 text-[clamp(1.75rem,5vw,2.5rem)] font-black leading-tight text-brand-600 [overflow-wrap:anywhere] focus:outline-none"
          >
            {donnees?.projet.name ?? "Reporting"}
          </h1>
          {donnees?.projet.archived && <span className={`${pastille} bg-loam-100 text-loam-700`}>Archivé</span>}
        </div>
        {donnees && <Onglets donnees={donnees} />}
        {donnees && (
          <p className="m-0 flex justify-end">
            <a
              href={`${ouvrirProjet(donnees.projet.id)}?vers=rapports`}
              className="inline-flex min-h-11 items-center px-2 text-sm text-loam-600 underline focus-visible:outline-2 focus-visible:outline-brand-600"
            >
              Ouvrir dans l'ancienne version
            </a>
          </p>
        )}
      </header>

      {introuvable ? (
        <p className="m-0 text-loam-700">
          Ce projet est introuvable, ou tu n'as pas accès à son reporting.{" "}
          <Link to="/projets" className={`${lienSouligne} text-brand-700`}>
            Voir les projets
          </Link>
        </p>
      ) : requete.isPending ? (
        <p role="status" className="text-loam-500">
          Chargement du reporting…
        </p>
      ) : !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le reporting.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-brand-600 text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Rapport d={donnees} />
      )}
    </div>
  );
}

function Onglets({ donnees }: { donnees: ReportingDuProjet }) {
  const base = `/projets/${donnees.projet.id}`;
  const autre = `${onglet} border-transparent text-loam-600 hover:text-brand-800`;
  return (
    <nav aria-label="Outils du projet" className="mt-2 flex flex-wrap items-end gap-1 border-b border-loam-900/10">
      <Link to={base} className={autre}>
        Accueil du projet
      </Link>
      <Link to={`${base}/activite`} className={autre}>
        Activité
      </Link>
      {donnees.onglets.messages && (
        <Link to={`${base}/messages`} className={autre}>
          Messages
        </Link>
      )}
      {donnees.onglets.taches && (
        <Link to={`${base}/taches`} className={autre}>
          Tâches
        </Link>
      )}
      {donnees.onglets.documents && (
        <Link to={`${base}/documents`} className={autre}>
          Documents
        </Link>
      )}
      <Link to={`${base}/reporting`} aria-current="page" className={`${onglet} border-brand-600 text-brand-800`}>
        Reporting
      </Link>
    </nav>
  );
}

function Rapport({ d }: { d: ReportingDuProjet }) {
  const v1 = `${ouvrirProjet(d.projet.id)}?vers=rapports`;
  return (
    <>
      {/* #1242 : le total, puis les trois natures qui le composent. */}
      <section aria-labelledby="reporting-heures" className="flex flex-col gap-3">
        <h2 id="reporting-heures" className="sr-only">
          Heures
        </h2>
        <dl className="m-0 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <Tuile libelle="Heures totales" valeur={heures(d.heures.total)} />
          <Tuile libelle="Facturables · dans le forfait" valeur={heures(d.heures.dans_le_forfait)} />
          <Tuile libelle="Hors forfait" valeur={heures(d.heures.hors_forfait)} />
          <Tuile libelle="Bénévoles" valeur={heures(d.heures.benevoles)} />
        </dl>
      </section>

      {d.finances ? (
        <section aria-labelledby="reporting-compta" className="flex flex-col gap-2">
          <h2 id="reporting-compta" className="sr-only">
            Compta
          </h2>
          <dl className="m-0 grid gap-4 sm:grid-cols-2">
            <Tuile libelle="Recettes (compta)" valeur={euros(d.finances.revenues_cents)} petite />
            <Tuile libelle="Dépenses (compta)" valeur={euros(d.finances.expenses_cents)} petite />
          </dl>
          <p className="m-0 text-xs text-loam-500">Montants HT : ventilations par projet (Administratif).</p>
        </section>
      ) : (
        d.projet.design && (
          // Un projet de design a son propre rapport (offre, facturé, encaissé,
          // dépenses ventilées) : la v1 tait les tuiles de compta, qui
          // afficheraient un 0,00 € lu comme un fait.
          <p className="m-0 rounded-xl border border-loam-200 bg-white px-4 py-3 text-loam-700" data-testid="reporting-design">
            L'argent d'un projet de design (offre, facturé, encaissé, dépenses ventilées) se lit encore dans{" "}
            <a href={v1} className={`${lienSouligne} text-brand-700`}>
              l'ancienne version
            </a>
            .
          </p>
        )
      )}

      {d.academy && <Academy a={d.academy} />}

      <section aria-labelledby="reporting-temps" className="flex flex-col gap-2">
        <h2 id="reporting-temps" className={intertitre}>
          Temps passé
        </h2>
        <TempsPasse pointages={d.pointages} />
        {/* #112 : la saisie n'est proposée que si le suivi est activé ; elle reste en v1. */}
        {d.suivi_du_temps ? (
          <p className="m-0">
            <a href={v1} className={`${bouton} border border-loam-900/15 bg-white text-brand-700 no-underline`}>
              Saisir du temps dans l'ancienne version
            </a>
          </p>
        ) : (
          <p className="m-0 rounded-lg bg-loam-100 p-3 text-sm text-loam-600" data-testid="reporting-suivi-desactive">
            Le suivi du temps est désactivé pour ce projet. Un·e admin peut l'activer dans les réglages du projet.
          </p>
        )}
      </section>
    </>
  );
}

function Tuile({ libelle, valeur, petite = false }: { libelle: string; valeur: string; petite?: boolean }) {
  return (
    <div className={tuile}>
      <dt className="text-sm text-loam-600">{libelle}</dt>
      <dd className={`m-0 font-semibold text-brand-700 [overflow-wrap:anywhere] ${petite ? "text-2xl" : "text-3xl"}`}>{valeur}</dd>
    </div>
  );
}

function Academy({ a }: { a: NonNullable<ReportingDuProjet["academy"]> }) {
  return (
    <section aria-labelledby="reporting-academy" className="flex flex-col gap-2">
      <h2 id="reporting-academy" className={intertitre}>
        Academy : inscriptions
      </h2>
      <div className="rounded-xl border border-loam-200 bg-white p-4 text-sm text-loam-800">
        <p className="m-0">
          <strong>{a.participants}</strong> participant(s) · recettes encaissées : <strong>{euros(a.encaisse_cents)}</strong>
        </p>
        {a.adhesions > 0 && (
          <p className="m-0 mt-1 text-loam-600">{a.adhesions === 1 ? "dont adhésion ASBL : 1 × 1 €" : `dont adhésions ASBL : ${a.adhesions} × 1 €`}</p>
        )}
        {a.categories.length > 0 && (
          <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0">
            {a.categories.map((c, i) => (
              <li key={`${c.label}-${i}`}>
                {c.label} :{" "}
                <span className="text-loam-600">
                  {c.prises}
                  {c.quota !== null ? `/${c.quota}` : ""}
                </span>
              </li>
            ))}
          </ul>
        )}
      </div>
    </section>
  );
}

function TempsPasse({ pointages }: { pointages: PointageDuProjet[] }) {
  if (pointages.length === 0) return <p className="m-0 rounded-xl border border-loam-200 bg-white px-4 py-3 text-loam-600">Aucun temps enregistré.</p>;
  return (
    <ul className="m-0 flex list-none flex-col overflow-hidden rounded-xl border border-loam-200 bg-white p-0">
      {pointages.map((p) => (
        <li
          key={p.id}
          className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 border-b border-loam-100 px-3 py-2 text-sm last:border-0"
          data-testid="reporting-pointage"
        >
          <span className="flex min-w-0 items-center gap-2.5">
            <span aria-hidden="true" className="flex-none">
              <Avatar name={p.personne ?? "?"} size={28} />
            </span>
            <span className="min-w-0 [overflow-wrap:anywhere]">
              <span className="font-medium text-loam-800">{p.personne ?? "Personne inconnue"}</span>
              {p.date && ` · ${date(p.date)}`}
              {p.description && ` · ${p.description}`}
            </span>
          </span>
          <span className="ml-auto flex-none text-loam-600">
            {heures(p.heures)} h · {NATURES[p.nature]}
          </span>
        </li>
      ))}
    </ul>
  );
}
