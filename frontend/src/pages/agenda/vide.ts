import type { Agenda, Evenement, TacheDatee } from "../../api/agenda";

// A week with nothing to show, and what it says: the same message for the list (phone) and the grid (#381).
export function semaineVide(donnees: Agenda, evenements: Evenement[], taches: TacheDatee[]): boolean {
  return evenements.length === 0 && taches.length === 0 && donnees.anniversaires.length === 0;
}

export function messageSemaineVide(donnees: Agenda): string {
  if (donnees.scope === "moi") return "Rien à ton agenda cette semaine.";
  if (donnees.show === "tasks") return "Aucune tâche datée cette semaine.";
  if (donnees.show === "events_tasks") return "Rien de prévu cette semaine.";
  return "Aucun événement cette semaine.";
}
