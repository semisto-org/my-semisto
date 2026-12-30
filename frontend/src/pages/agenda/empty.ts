import type { Agenda, Event, DatedTask } from "../../api/agenda";

// A week with nothing to show, and what it says: the same message for the list (phone) and the grid (#381).
export function emptyWeek(data: Agenda, events: Event[], tasks: DatedTask[]): boolean {
  return events.length === 0 && tasks.length === 0 && data.anniversaires.length === 0;
}

export function emptyWeekMessage(data: Agenda): string {
  if (data.scope === "mine") return "Rien à ton agenda cette semaine.";
  if (data.show === "tasks") return "Aucune tâche datée cette semaine.";
  if (data.show === "events_tasks") return "Rien de prévu cette semaine.";
  return "Aucun événement cette semaine.";
}
