import { useUpcoming, useOverdue, useNotAssigned } from "../../api/reports";
import { Failure, initialFailure } from "../../ui/Failure";
import { ReportFrame, inFailure, WorkList } from "./shared";

// « Tâches »: the open work of the projects one can read, by date, by delay, and
// what nobody has taken. Read only, with MY rights.

export function UpcomingReport() {
  const query = useUpcoming(14);
  return (
    <ReportFrame section="tasks" title="À venir" intro="Le travail ouvert qui arrive à échéance dans les 14 prochains jours, aujourd'hui compris." ready={!!query.data} itemKey="a-venir" busy={query.isPlaceholderData}>
      {inFailure(query) ? (
        <Failure what="ce rapport" query={query} testId="rapports-echec" />
      ) : !query.data ? null : (
        <WorkList items={query.data.items} empty="Rien n'arrive à échéance dans les 14 prochains jours." name="Travail à venir" />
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
    <ReportFrame section="tasks" title="En retard" intro="Le travail ouvert dont l'échéance est passée, groupé par ampleur du retard." ready={!!d} itemKey="retards">
      {initialFailure(query) ? (
        <Failure what="ce rapport" query={query} testId="rapports-echec" />
      ) : !d ? null : d.total === 0 ? (
        <WorkList items={[]} empty="Rien n'est en retard. Bravo." name="Travail en retard" />
      ) : (
        TRANCHES.filter(([k]) => d.buckets[k].length > 0).map(([k, label]) => (
          <section key={k} className="flex flex-col gap-2" data-testid={`retard-${k}`}>
            <h2 className="m-0 text-lg font-black text-encre">{label}</h2>
            <WorkList items={d.buckets[k]} empty="" name={label} />
          </section>
        ))
      )}
    </ReportFrame>
  );
}

export function NotAssignedReport() {
  const query = useNotAssigned();
  return (
    <ReportFrame section="tasks" title="Sans personne" intro="Le travail ouvert que personne n'a pris." ready={!!query.data} itemKey="non-assignes">
      {initialFailure(query) ? (
        <Failure what="ce rapport" query={query} testId="rapports-echec" />
      ) : !query.data ? null : (
        <WorkList items={query.data.items} empty="Tout le travail ouvert a quelqu'un dessus." name="Travail non assigné" />
      )}
    </ReportFrame>
  );
}
