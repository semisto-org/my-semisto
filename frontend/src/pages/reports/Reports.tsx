import { Link } from "react-router";
import { useUpcoming, useOverdue, useNotAssigned, useSummary } from "../../api/reports";
import { Failure, initialFailure } from "../../ui/Failure";
import { hours } from "../../ui/HoursRatio";
import { card as cardClass, ReportFrame, inFailure, WorkList } from "./shared";

// Les rapports du hub (v2), d'après la v1 `/reports` : la synthèse (heures par
// projet), puis un écran par rapport. Lecture seule, avec MES droits.

export function Reports() {
  const query = useSummary();
  const d = query.data;
  return (
    <ReportFrame titre="Rapports" intro="Une synthèse de ce qui se passe dans le hub, avec les projets que tu peux voir." pret={!!d} cle="rapports">
      {initialFailure(query) ? (
        <Failure quoi="la synthèse" query={query} testId="rapports-echec" />
      ) : !d ? null : (
        <>
          <p className={`m-0 flex flex-col ${cardClass} p-5`}>
            <span className="text-3xl font-black text-encre" data-testid="rapports-total">
              {hours(d.total_hours)}
            </span>
            <span className="text-sm text-texte-discret">Heures enregistrées, tous projets</span>
          </p>
          <h2 className="m-0 text-lg font-black text-encre">Par projet</h2>
          {d.projects.length === 0 ? (
            <p className="m-0 text-encre-douce" data-testid="rapports-aucun-projet">
              Aucun projet.
            </p>
          ) : (
            <ul className={`m-0 list-none p-0 ${cardClass} divide-y divide-encre/10`} aria-label="Heures par projet">
              {d.projects.map((p) => (
                <li key={p.id} className="flex min-w-0 items-center justify-between gap-3 px-4" data-testid="rapports-projet">
                  <Link to={`/projects/${p.id}/reporting`} className="inline-flex min-h-11 items-center font-bold text-encre hover:underline focus-visible:outline-2 focus-visible:outline-prune [overflow-wrap:anywhere]">
                    {p.name}
                  </Link>
                  <span className="text-encre-douce">{hours(p.hours)}</span>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </ReportFrame>
  );
}

export function UpcomingReport() {
  const query = useUpcoming(14);
  return (
    <ReportFrame titre="À venir" intro="Le travail ouvert qui arrive à échéance dans les 14 prochains jours, aujourd'hui compris." pret={!!query.data} cle="a-venir" busy={query.isPlaceholderData}>
      {inFailure(query) ? (
        <Failure quoi="ce rapport" query={query} testId="rapports-echec" />
      ) : !query.data ? null : (
        <WorkList items={query.data.items} vide="Rien n'arrive à échéance dans les 14 prochains jours." nom="Travail à venir" />
      )}
    </ReportFrame>
  );
}

const TRANCHES: ["today" | "this_week" | "last_week" | "older", string][] = [
  ["today", "Depuis hier"],
  ["this_week", "Cette semaine"],
  ["last_week", "La semaine dernière"],
  ["older", "Plus ancien"],
];

export function OverdueReport() {
  const query = useOverdue();
  const d = query.data;
  return (
    <ReportFrame titre="En retard" intro="Le travail ouvert dont l'échéance est passée, groupé par ampleur du retard." pret={!!d} cle="retards">
      {initialFailure(query) ? (
        <Failure quoi="ce rapport" query={query} testId="rapports-echec" />
      ) : !d ? null : d.total === 0 ? (
        <WorkList items={[]} vide="Rien n'est en retard. Bravo." nom="Travail en retard" />
      ) : (
        TRANCHES.filter(([k]) => d.buckets[k].length > 0).map(([k, label]) => (
          <section key={k} className="flex flex-col gap-2" data-testid={`retard-${k}`}>
            <h2 className="m-0 text-lg font-black text-encre">
              {label} <span className="font-bold text-texte-discret">({d.buckets[k].length})</span>
            </h2>
            <WorkList items={d.buckets[k]} vide="" nom={label} />
          </section>
        ))
      )}
    </ReportFrame>
  );
}

export function NotAssignedReport() {
  const query = useNotAssigned();
  return (
    <ReportFrame titre="Non assignés" intro="Le travail ouvert que personne n'a pris." pret={!!query.data} cle="non-assignes">
      {initialFailure(query) ? (
        <Failure quoi="ce rapport" query={query} testId="rapports-echec" />
      ) : !query.data ? null : (
        <WorkList items={query.data.items} vide="Tout le travail ouvert a quelqu'un dessus." nom="Travail non assigné" />
      )}
    </ReportFrame>
  );
}
