import { useRef } from "react";
import { ProjectTabs } from "./ProjectTabs";
import { listDate } from "../../lib/dates";
import { Link, useParams } from "react-router";
import { Breadcrumb } from "../../ui/Navigation";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { ApiError } from "../../api/client";
import { useProjectReporting, type ClockingKind, type ProjectClocking, type ProjectReporting } from "../../api/projectReporting";
import { Avatar } from "../../ui/Avatar";
import { useFocusToArrival } from "./arrivalAnnouncement";
import { DesignReport } from "./DesignReport";

// L'onglet « Reporting » d'un projet, d'après l'écran v1 (reporting/show) :
// les quatre tuiles d'heures (le total, puis le facturable dans le forfait, le
// hors forfait et le bénévole qui le composent), les recettes et dépenses de
// la compta, la section Academy d'une session, puis « Temps passé ». Lecture
// seulement, sauf pour un projet de design : son rapport (RapportDesign) écrit
// le devis et le statut interne. La saisie de temps ouvre « Mes heures » (Nouveau timesheet), réglé sur ce projet.

const buttonClass = "inline-flex min-h-11 items-center justify-center gap-1.5 rounded-full px-4 text-[15px] font-bold md:min-h-[38px] md:text-bouton focus-visible:outline-2 focus-visible:outline-prune";
const badgeClass = "rounded-full px-2.5 py-0.5 text-pastille font-bold";
const underlinedLinkClass = "font-bold underline focus-visible:outline-2 focus-visible:outline-prune";
// Pastel StatTiles of the design system, lavande, blé, rose, pousse in turn.
const tileClass = "flex flex-col-reverse gap-1 rounded-carte px-[18px] py-4 nth-[4n+1]:bg-tuile-lavande nth-[4n+2]:bg-tuile-ble nth-[4n+3]:bg-tuile-rose nth-[4n+4]:bg-tuile-pousse";
const subheadingClass = "m-0 text-sm font-semibold uppercase tracking-wide text-texte-discret";

// Comme `number_with_precision(…, precision: 2, strip_insignificant_zeros: true)` en v1.
const hours = (h: number) => new Intl.NumberFormat("fr-BE", { maximumFractionDigits: 2 }).format(h);
const euros = (cents: number) => new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100);
// Comme la v1 : jj/mm/aaaa.
const date = (iso: string | null) => (iso ? listDate(iso) : null);

// Les libellés de la v1, tels quels (#1242 : la ligne hors forfait reste facturable).
const KINDS: Record<ClockingKind, string> = {
  facturable: "facturable",
  hors_forfait: "Facturable · hors forfait",
  benevole: "bénévole",
};

export function Reporting() {
  const { id } = useParams();
  const projectId = Number(id);
  const valid = Number.isInteger(projectId) && projectId > 0;
  const query = useProjectReporting(projectId);
  const title = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  // Le titre prend le focus à l'arrivée du reporting, et aussi quand il ne
  // vient pas (introuvable, ou erreur à réessayer) : jamais BODY.
  useFocusToArrival(data ? data.projet.id : notFound ? "introuvable" : query.isError ? "erreur" : null, title);

  return (
    <div className="flex max-w-page flex-col gap-6 pb-10">
      <header className="flex flex-col gap-2">
        <Breadcrumb items={[{ libelle: "Projets", to: "/projects" }, ...(data ? [{ libelle: data.projet.name, to: `/projects/${data.projet.id}` }] : [])]} />
        {data && (
          <p className="m-0 flex flex-wrap items-center gap-2">
            <PoleChip pole={poleFromKey(data.projet.pole?.key)} label={data.projet.pole?.label ?? data.projet.kind} />
          </p>
        )}
        <div className="flex flex-wrap items-center gap-3">
          <h1
            ref={title}
            tabIndex={-1}
            className="m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] focus:outline-none"
          >
            {data?.projet.name ?? "Reporting"}
          </h1>
          {data?.projet.archived && <span className={`${badgeClass} bg-encre/7 text-encre-douce`}>Archivé</span>}
        </div>
        {data && <ProjectTabs projetId={data.projet.id} courant="reporting" known={data.onglets} />}
      </header>

      {notFound ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'as pas accès à son reporting.{" "}
          <Link to="/projects" className={`${underlinedLinkClass} text-prune`}>
            Voir les projets
          </Link>
        </p>
      ) : query.isPending ? (
        <p role="status" className="text-texte-discret">
          Chargement du reporting…
        </p>
      ) : !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger le reporting.</p>
          <button type="button" onClick={() => void query.refetch().finally(() => title.current?.focus())} className={`${buttonClass} bg-vert-action text-white`}>
            Réessayer
          </button>
        </div>
      ) : (
        <Report d={data} />
      )}
    </div>
  );
}

function Report({ d }: { d: ProjectReporting }) {
  return (
    <>
      {/* #1242 : le total, puis les trois natures qui le composent. */}
      <section aria-labelledby="reporting-heures" className="flex flex-col gap-3">
        <h2 id="reporting-heures" className="sr-only">
          Heures
        </h2>
        <dl className="m-0 grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <Tile libelle="Heures totales" valeur={hours(d.heures.total)} />
          <Tile libelle="Facturables · dans le forfait" valeur={hours(d.heures.in_package)} />
          <Tile libelle="Hors forfait" valeur={hours(d.heures.hors_forfait)} />
          <Tile libelle="Heures bénévoles" valeur={hours(d.heures.volunteers)} />
        </dl>
      </section>

      {d.finances ? (
        <section aria-labelledby="reporting-compta" className="flex flex-col gap-2">
          <h2 id="reporting-compta" className="sr-only">
            Compta
          </h2>
          <dl className="m-0 grid gap-4 sm:grid-cols-2">
            <Tile libelle="Recettes (compta)" valeur={euros(d.finances.revenues_cents)} small />
            <Tile libelle="Dépenses (compta)" valeur={euros(d.finances.expenses_cents)} small />
          </dl>
          <p className="m-0 text-xs text-texte-discret">Montants HT : ventilations par projet (Administratif).</p>
        </section>
      ) : (
        // Un projet de design a son propre rapport (l'argent, puis le temps),
        // comme en v1 (reporting/_design_finances) : les tuiles de compta y
        // afficheraient un 0,00 € qui se lirait comme un fait.
        d.projet.design && <DesignReport projetId={d.projet.id} />
      )}

      {d.academy && <Academy a={d.academy} />}

      <section aria-labelledby="reporting-temps" className="flex flex-col gap-2">
        <h2 id="reporting-temps" className={subheadingClass}>
          Temps passé
        </h2>
        <PastTime clockings={d.clockings} />
        {/* #112 : la saisie n'est proposée que si le suivi est activé ; elle ouvre « Mes heures » réglé sur ce projet. */}
        {d.time_tracking ? (
          <p className="m-0">
            <Link to={`/my/timesheets?${new URLSearchParams({ project: String(d.projet.id) })}`} className={`${buttonClass} border border-encre/14 bg-white text-prune no-underline`}>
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

function Tile({ libelle: label, valeur: value, small = false }: { libelle: string; valeur: string; small?: boolean }) {
  return (
    <div className={tileClass}>
      <dt className="text-libelle text-encre-douce">{label}</dt>
      <dd className={`m-0 font-black leading-none tabular-nums text-encre [overflow-wrap:anywhere] ${small ? "text-2xl" : "text-chiffre"}`}>{value}</dd>
    </div>
  );
}

function Academy({ a }: { a: NonNullable<ProjectReporting["academy"]> }) {
  return (
    <section aria-labelledby="reporting-academy" className="flex flex-col gap-2">
      <h2 id="reporting-academy" className={subheadingClass}>
        Academy : inscriptions
      </h2>
      <div className="rounded-xl border border-encre/10 bg-white p-4 text-sm text-encre">
        <p className="m-0">
          <strong>{a.participants}</strong> participant(s) · recettes encaissées : <strong>{euros(a.collected_cents)}</strong>
        </p>
        {a.memberships > 0 && (
          <p className="m-0 mt-1 text-texte-discret">{a.memberships === 1 ? "dont adhésion ASBL : 1 × 1 €" : `dont adhésions ASBL : ${a.memberships} × 1 €`}</p>
        )}
        {a.categories.length > 0 && (
          <ul className="m-0 mt-2 flex list-none flex-col gap-1 p-0">
            {a.categories.map((c, i) => (
              <li key={`${c.label}-${i}`}>
                {c.label} :{" "}
                <span className="text-texte-discret">
                  {c.taken}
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

function PastTime({ clockings: clockings }: { clockings: ProjectClocking[] }) {
  if (clockings.length === 0) return <p className="m-0 rounded-xl border border-encre/10 bg-white px-4 py-3 text-texte-discret">Aucun temps enregistré.</p>;
  return (
    <ul className="m-0 flex list-none flex-col overflow-hidden rounded-xl border border-encre/10 bg-white p-0">
      {clockings.map((p) => (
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
            {hours(p.heures)} h · {KINDS[p.nature]}
          </span>
        </li>
      ))}
    </ul>
  );
}
