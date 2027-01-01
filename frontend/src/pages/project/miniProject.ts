import type { ProjectTask, TaskList } from "../../api/projectTodoset";

// A mini-project is a list of the hub's « Tâches » section whose groups are steps.
// A step is done when nothing is left in it and something was done; the current
// one is the first that is not.

export type Step = { id: number; title: string; tasks: ProjectTask[]; completed: ProjectTask[]; total: number; state: "done" | "current" | "next" };

export function stepsOf(list: TaskList): Step[] {
  let current = false;
  return list.groups.map((g) => {
    const completed = list.completed.filter((t) => t.group_id === g.id);
    const done = g.tasks.length === 0 && completed.length > 0;
    const state = done ? "done" : current ? "next" : "current";
    if (!done) current = true;
    return { id: g.id, title: g.title, tasks: g.tasks, completed, total: g.tasks.length + completed.length, state };
  });
}

// « 2 faites sur 5 », « 0 faite sur 4 ».
export const doneOutOf = (done: number, total: number) => `${done} faite${done > 1 ? "s" : ""} sur ${total}`;

const names = (l: string[]) => (l.length <= 1 ? l.join("") : `${l.slice(0, -1).join(", ")} et ${l[l.length - 1]}`);

// « au groupe CA », « aux groupes CA et Compta ».
export const toGroups = (groups: { name: string }[]) => `${groups.length > 1 ? "aux groupes" : "au groupe"} ${names(groups.map((g) => g.name))}`;
