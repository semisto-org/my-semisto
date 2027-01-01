import { useState } from "react";
import type { TaskList } from "../../api/projectTodoset";
import { Icon } from "../../ui/Icon";
import { AddGroup } from "./TasksOrganisation";
import { Addition, Completed, GroupHeader, Rows, useScreen } from "./Tasks";
import { doneOutOf, stepsOf } from "./miniProject";

// The steps of a mini-project, one under the other along a line: what is done is
// checked, the current step is open, the next ones wait folded. Tasks that are in
// no step stay at the top, without a number.

const DOT = { done: "bg-vert-action text-white", current: "bg-prune text-white", next: "bg-tuile-lavande text-prune" };
const STATE = { done: "faite", current: "en cours", next: "à venir" };

export function TaskSteps({ list }: { list: TaskList }) {
  const screen = useScreen();
  const steps = stepsOf(list);
  const loose = list.completed.filter((t) => !steps.some((s) => s.id === t.group_id));
  // What the person folded or unfolded; otherwise only the current step is open.
  const [folds, setFolds] = useState<Record<number, boolean>>({});
  const add = !screen.singleReading;

  return (
    <div className="flex flex-col">
      {(steps.length === 0 || list.tasks.length > 0 || loose.length > 0) && (
        <div className={steps.length > 0 ? "mb-3" : ""}>
          <Completed block={String(list.id)} tasks={loose} fallbacks={[`ajout-${list.id}`]} />
          <Rows tasks={list.tasks} fallbacks={[`ajout-${list.id}`]} containerId={list.id} />
          {add && <Addition container={{ kind: "liste", id: list.id }} name={steps.length > 0 ? "les tâches sans étape" : `« ${list.title} »`} />}
        </div>
      )}
      {steps.length > 0 && (
        <ol className="m-0 flex list-none flex-col p-0" data-testid="steps">
          {steps.map((s, i) => {
            const open = folds[s.id] ?? s.state === "current";
            return (
              <li key={s.id} className="flex gap-3.5">
                <span aria-hidden="true" className="flex w-7 flex-none flex-col items-center gap-1 pt-2">
                  <span className={`flex size-7 flex-none items-center justify-center rounded-full text-sm font-black ${DOT[s.state]}`}>{s.state === "done" ? <Icon name="check" size={16} /> : i + 1}</span>
                  {i < steps.length - 1 && <span className="-mb-1 w-0.5 flex-1 bg-tuile-lavande" />}
                </span>
                <section aria-labelledby={`groupe-${s.id}`} className={`flex min-w-0 flex-1 flex-col ${open ? "pb-4" : "pb-1.5"}`}>
                  <GroupHeader
                    g={s}
                    listId={list.id}
                    siblings={list.groups}
                    Title="h2"
                    step={{ state: `Étape ${i + 1} sur ${steps.length}, ${STATE[s.state]}`, count: s.total === 0 ? "Vide" : doneOutOf(s.completed.length, s.total), open, onToggle: () => setFolds((f) => ({ ...f, [s.id]: !open })) }}
                  />
                  {open && (
                    <>
                      <Completed block={String(s.id)} tasks={s.completed} fallbacks={[`ajout-${s.id}`, `groupe-${s.id}`]} />
                      <Rows tasks={s.tasks} fallbacks={[`ajout-${s.id}`, `groupe-${s.id}`]} containerId={s.id} />
                      {add && <Addition container={{ kind: "liste", id: s.id }} name={`l'étape « ${s.title} »`} />}
                    </>
                  )}
                </section>
              </li>
            );
          })}
        </ol>
      )}
      {add && (
        <div className="mt-1 sm:pl-[42px]">
          <AddGroup step listId={list.id} titleList={list.title} hubId={screen.hubId} projectId={screen.projectId} announce={screen.announce} />
        </div>
      )}
    </div>
  );
}
