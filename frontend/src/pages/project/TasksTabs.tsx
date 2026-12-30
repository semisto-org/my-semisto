import { useLocation } from "react-router";
import { SectionTabs } from "../../ui/Navigation";

// The pages of « Tâches »: the lists, then the open work seen by date, by delay,
// without anyone on it, and by person (the former task reports).
const PAGES: [string, string][] = [
  ["/tasks", "Listes"],
  ["/tasks/upcoming", "À venir"],
  ["/tasks/overdue", "En retard"],
  ["/tasks/unassigned", "Sans personne"],
  ["/tasks/people", "Par personne"],
];

export function TasksTabs() {
  const { pathname } = useLocation();
  const here = pathname.replace(/\/+$/, "");
  // A list or a task opens over the lists.
  const current = PAGES.some(([path]) => path === here) ? here : "/tasks";
  return <SectionTabs label="Vues des tâches" data-testid="tasks-tabs" scrollCurrentIntoView items={PAGES.map(([path, label]) => ({ key: path, label, url: `/app${path}`, current: path === current }))} />;
}
