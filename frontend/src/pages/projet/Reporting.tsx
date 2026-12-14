import { useRef } from "react";
import { Link, useParams } from "react-router";
import { Breadcrumb } from "../../ui/Navigation";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { ApiError } from "../../api/client";
import { useReportingDuProjet, type NaturePointage, type PointageDuProjet, type ReportingDuProjet } from "../../api/projectReporting";
import { Avatar } from "../../ui/Avatar";
import { useFocusALArrivee } from "./annonceDArrivee";
import { RapportDesign } from "./RapportDesign";

// L'onglet « Reporting » d'un projet, d'après l'écran v1 (reporting/show) :
// les quatre tuiles d'heures (le total, puis le facturable dans le forfait, le
// hors forfait et le bénévole qui le composent), les recettes et dépenses de
// la compta, la section Academy d'une session, puis « Temps passé ». Lecture
// seulement, sauf pour un projet de design : son rapport (RapportDesign) écrit
// le devis et le statut interne. La saisie de temps ouvre « Mes heures » (Nouveau timesheet), réglé sur ce projet.

const bouton = "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-[15px] font-bold focus-visible:outline-2 focus-visible:outline-prune";
const pastille = "rounded-full px-2.5 py-0.5 text-pastille font-bold";
const onglet =
  "-mb-px inline-flex min-h-11 items-center border-b-[3px] px-0 text-corps font-bold no-underline [overflow-wrap:anywhere] focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const lienSouligne = "font-bold underline focus-visible:outline-2 focus-visible:outline-prune";
const tuile = "flex flex-col-reverse gap-1 rounded-2xl border border-encre/7 bg-canevas/70 p-5";
const intertitre = "m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret";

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
    <div className="flex max-w-[1008px] flex-col gap-6 pb-10">
      <header className="flex flex-col gap-2">
        <Breadcrumb items={[{ libelle: "Projets", to: "/projets" }, ...(donnees ? [{ libelle: donnees.projet.name, to: `/projets/${donnees.projet.id}` }] : [])]} />
        {donnees && (
          <p className="m-0 flex flex-wrap items-center gap-2">
            <PoleChip pole={poleFromKey(donnees.projet.pole?.key)} label={donnees.projet.pole?.label ?? donnees.projet.kind} />
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <h1
            ref={titre}
            tabIndex={-1}
            className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none"
          >
            {donnees?.projet.name ?? "Reporting"}
          </h1>
          {donnees?.projet.archived && <span className={`${pastille} bg-tuile-lavande text-encre-douce`}>Archivé</span>}
        </div>
        {donnees && <Onglets donnees={donnees} />}
      </header>

      {introuvable ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'as pas accès à son reporting.{" "}
          <Link to="/projets" className={`${lienSouligne} text-prune`}>
            Voir les projets
          </Link>
        </p>
      ) : requete.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement du reporting…
        </p>
      ) : !donnees ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le reporting.</p>
          <button type="button" onClick={() => void requete.refetch().finally(() => titre.current?.focus())} className={`${bouton} bg-vert-action text-white`}>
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
  const autre = `${onglet} border-transparent text-texte-discret hover:text-encre`;
  return (
    <nav aria-label="Outils du projet" className="mt-2 flex flex-wrap items-end gap-x-7 border-b border-encre/12">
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
      <Link to={`${base}/reporting`} aria-current="page" className={`${onglet} border-prune text-encre`}>
        Reporting
      </Link>
    </nav>
  );
}

function Rapport({ d }: { d: ReportingDuProjet }) {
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
          <p className="m-0 text-xs text-texte-discret">Montants HT : ventilations par projet (Administratif).</p>
        </section>
      ) : (
        // Un projet de design a son propre rapport (l'argent, puis le temps),
        // comme en v1 (reporting/_design_finances) : les tuiles de compta y
        // afficheraient un 0,00 € qui se lirait comme un fait.
        d.projet.design && <RapportDesign projetId={d.projet.id} />
      )}

      {d.academy && <Academy a={d.academy} />}

      <section aria-labelledby="reporting-temps" className="flex flex-col gap-2">
        <h2 id="reporting-temps" className={intertitre}>
          Temps passé
        </h2>
        <TempsPasse pointages={d.pointages} />
        {/* #112 : la saisie n'est proposée que si le suivi est activé ; elle ouvre « Mes heures » réglé sur ce projet. */}
        {d.suivi_du_temps ? (
          <p className="m-0">
            <Link to={`/my/timesheets?${new URLSearchParams({ projet: String(d.projet.id) })}`} className={`${bouton} border border-encre/14 bg-white text-prune no-underline`}>
              Saisir du temps
            </Link>
          </p>
        ) : (
          <p className="m-0 rounded-lg bg-tuile-lavande p-3 text-sm text-encre-douce" data-testid="reporting-suivi-desactive">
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
      <dt className="text-sm text-texte-discret">{libelle}</dt>
      <dd className={`m-0 font-semibold text-prune [overflow-wrap:anywhere] ${petite ? "text-2xl" : "text-3xl"}`}>{valeur}</dd>
    </div>
  );
}

function Academy({ a }: { a: NonNullable<ReportingDuProjet["academy"]> }) {
  return (
    <section aria-labelledby="reporting-academy" className="flex flex-col gap-2">
      <h2 id="reporting-academy" className={intertitre}>
        Academy : inscriptions
      </h2>
      <div className="rounded-xl border border-encre/10 bg-white p-4 text-sm text-encre">
        <p className="m-0">
          <strong>{a.participants}</strong> participant(s) · recettes encaissées : <strong>{euros(a.encaisse_cents)}</strong>
        </p>
        {a.adhesions > 0 && (
          <p className="m-0 mt-1 text-texte-discret">{a.adhesions === 1 ? "dont adhésion ASBL : 1 × 1 €" : `dont adhésions ASBL : ${a.adhesions} × 1 €`}</p>
        )}
        {a.categories.length > 0 && (
          <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0">
            {a.categories.map((c, i) => (
              <li key={`${c.label}-${i}`}>
                {c.label} :{" "}
                <span className="text-texte-discret">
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
  if (pointages.length === 0) return <p className="m-0 rounded-xl border border-encre/10 bg-white px-4 py-3 text-texte-discret">Aucun temps enregistré.</p>;
  return (
    <ul className="m-0 flex list-none flex-col overflow-hidden rounded-xl border border-encre/10 bg-white p-0">
      {pointages.map((p) => (
        <li
          key={p.id}
          className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 border-b border-encre/7 px-3 py-2 text-sm last:border-0"
          data-testid="reporting-pointage"
        >
          <span className="flex min-w-0 items-center gap-2.5">
            <span aria-hidden="true" className="flex-none">
              <Avatar name={p.personne ?? "?"} size={28} />
            </span>
            <span className="min-w-0 [overflow-wrap:anywhere]">
              <span className="font-medium text-encre">{p.personne ?? "Personne inconnue"}</span>
              {p.date && ` · ${date(p.date)}`}
              {p.description && ` · ${p.description}`}
            </span>
          </span>
          <span className="ml-auto flex-none text-texte-discret">
            {heures(p.heures)} h · {NATURES[p.nature]}
          </span>
        </li>
      ))}
    </ul>
  );
}
