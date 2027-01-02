import type { TaskTargets } from "../../api/meetings";
import type { Option } from "../../ui/SearchableList";

// Where a task decided in a meeting goes (Michael, 2027-01-01): the one list of an
// Academy activity, a list of « Tâches », or, while they last, a project. The same
// choice when it is added and when it is filed afterwards.
//   · "p:12" is a project or an activity (its tasks without a group), "l:34" a list.

export type Destination = { project_id: number } | { todolist_recording_id: number };

export function destination(value: string): Destination | null {
  const id = Number(value.slice(2));
  if (!id) return null;
  return value.startsWith("p:") ? { project_id: id } : { todolist_recording_id: id };
}

// Said of a task left without a list: nothing is lost, it waits in « Tâches ».
export const withoutChoice = (t: TaskTargets | null | undefined) => (t?.default_activity ? `La liste de « ${t.default_activity} »` : "Sans liste, à ranger plus tard");

const activities = (t: TaskTargets | null | undefined): Option[] => (t?.activities ?? []).map((a) => ({ value: `p:${a.id}`, label: a.name, group: "Activités Academy" }));
const collective = (t: TaskTargets | null | undefined): Option[] => (t?.collective_lists ?? []).map((l) => ({ value: `l:${l.id}`, label: l.title, group: "Listes de Tâches" }));

// When adding: no list yet, or the one it belongs to.
export const birthOptions = (t: TaskTargets | null | undefined): Option[] => [
  { value: "", label: withoutChoice(t) },
  ...activities(t),
  ...collective(t),
  ...(t?.projects ?? []).map((p) => ({ value: `p:${p.id}`, label: p.name, group: "Équipes et activités" })),
];

// When filing: a precise list, those of the projects included.
export const filingOptions = (t: TaskTargets | null | undefined): Option[] => [...activities(t), ...collective(t), ...(t?.lists ?? []).map((l) => ({ value: `l:${l.id}`, label: l.label, group: "Équipes et activités" }))];
