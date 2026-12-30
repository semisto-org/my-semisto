import { useContext, useId, useMemo, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { Link } from "react-router";
import { useCocher, useCocherRappel, useMaJournee, useOuvertes, type Tache } from "../../api/myTasks";
import { useAnnouncer } from "../../lib/announce";
import { ecartEnJours } from "../../lib/dates";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { ouvrirRecording } from "../../lib/v1";
import { NouvelleTache } from "../../pages/MesTachesGestes";
import { PanelActions, meta } from "./Panel";
import { dueLabel } from "./time";

// « Tâches » of the My Bar. The panel spans the bar (fullBar in MyBar).
// « Nouvelle tâche » sits in the title row, beside « Toutes mes tâches », and
// opens the same quick-create form as « Mes tâches ». Then the « Tâches
// prioritaires » box (the ↑ arrow promotes a line, ↓ takes it back). Below
// that, the three chips filter the rest:
// « Pour aujourd'hui » is overdue or due today, « En retard » is due before
// today, « Cette semaine » is due in the next seven days, « Toutes » is every
// open line (dated first, by due date, then the undated ones). A priority line
// stays in its box, so a chip never repeats it. The panel body scrolls under
// its title row, so a long « Toutes » list stays reachable.

export type TaskTab = "today" | "overdue" | "week" | "all";
type Line = { kind: "task"; t: Tache } | { kind: "reminder"; r: { id: number; title: string; due_on: string | null; hub_id: number } };

const dueOf = (l: Line) => (l.kind === "task" ? l.t.due_on : l.r.due_on);
const keyOf = (l: Line) => (l.kind === "task" ? `t${l.t.id}` : `r${l.r.id}`);
const priorityTask = (l: Line): l is { kind: "task"; t: Tache } => l.kind === "task" && l.t.prioritaire;

export function inTab(l: Line, tab: TaskTab, today: string): boolean {
  if (tab === "all") return true;
  const due = dueOf(l);
  const gap = due ? ecartEnJours(due, today) : null;
  if (tab === "overdue") return gap !== null && gap < 0;
  if (tab === "week") return gap !== null && gap > 0 && gap <= 7;
  return gap !== null && gap <= 0;
}

const TABS: { id: TaskTab; label: string }[] = [
  { id: "today", label: "Pour aujourd'hui" },
  { id: "overdue", label: "En retard" },
  { id: "week", label: "Cette semaine" },
  { id: "all", label: "Toutes" },
];

// Dated lines first, soonest due first, then the undated ones (stable otherwise).
export function byDue(a: Line, b: Line): number {
  const x = dueOf(a);
  const y = dueOf(b);
  if (x === y) return 0;
  if (!x) return 1;
  if (!y) return -1;
  return x < y ? -1 : 1;
}

const EMPTY: Record<TaskTab, string> = {
  today: "Rien pour aujourd'hui.",
  overdue: "Rien en retard.",
  week: "Rien d'autre cette semaine.",
  all: "Aucune autre tâche ouverte.",
};

export function TasksPanel({ onDone }: { onDone: () => void }) {
  const open = useOuvertes();
  const [tab, setTab] = useState<TaskTab>("today");
  const [creating, setCreating] = useState(false);
  const [announce, setAnnounce] = useAnnouncer();
  const formId = useId();
  const newTask = useRef<HTMLButtonElement>(null);
  const actions = useContext(PanelActions);

  const today = open.data?.date ?? new Date().toISOString().slice(0, 10);
  const lines: Line[] = useMemo(
    () => [...(open.data?.taches ?? []).map((t) => ({ kind: "task" as const, t })), ...(open.data?.rappels ?? []).map((r) => ({ kind: "reminder" as const, r }))],
    [open.data],
  );
  const priority = lines.filter(priorityTask);
  const rest = lines.filter((l) => l.kind !== "task" || !l.t.prioritaire);
  const counts = Object.fromEntries(TABS.map((x) => [x.id, rest.filter((l) => inTab(l, x.id, today)).length])) as Record<TaskTab, number>;
  const inChip = rest.filter((l) => inTab(l, tab, today));
  const shown = tab === "all" ? [...inChip].sort(byDue) : inChip;
  const several = (open.data?.hubs.length ?? 0) > 1;
  const hubName = (id: number | null) => (several ? (open.data?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const priorityTitle = useId();

  return (
    <div className="flex min-h-0 flex-1 flex-col overflow-y-auto px-5 pb-4">
      {actions &&
        createPortal(
          <button
            ref={newTask}
            type="button"
            aria-expanded={creating}
            aria-controls={creating ? formId : undefined}
            onClick={() => setCreating((v) => !v)}
            className="inline-flex min-h-11 items-center gap-1.5 rounded-icone bg-vert-action px-3 text-secondaire font-bold text-white hover:bg-vert-action-fort focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
          >
            <span aria-hidden="true">+</span> Nouvelle tâche
          </button>,
          actions,
        )}
      {creating && (
        <div className="mt-3">
          <NouvelleTache
            id={formId}
            annoncer={setAnnounce}
            onFermer={() => {
              // Move focus out before the form unmounts. Otherwise focus falls
              // on the page and My Bar treats that as leaving the panel.
              newTask.current?.focus();
              setCreating(false);
            }}
          />
        </div>
      )}
      <p role="status" className="sr-only" data-testid="my-bar-tasks-status">
        {announce}
      </p>
      {open.isPending ? (
        <p className={`${meta} mt-3`}>Chargement…</p>
      ) : open.isError ? (
        <p role="alert" className="m-0 mt-3 text-sm text-ton-erreur">
          Impossible de charger tes tâches.
        </p>
      ) : (
        <>
          <section aria-labelledby={priorityTitle} data-testid="up-next" className="mt-3 rounded-2xl border border-encre/10 bg-white p-4">
            <div className="flex items-center gap-3">
              <h3 id={priorityTitle} className="m-0 rounded-lg bg-encre px-3 py-1 text-sur-titre font-black uppercase tracking-[0.12em] text-white">
                Tâches prioritaires
              </h3>
              <span aria-hidden="true" className="h-px flex-1 bg-encre/10" />
            </div>
            <p className="m-0 mt-3 text-sm text-texte-discret" data-testid="up-next-blank">
              Clique la flèche ↑ à côté d'une tâche pour la placer dans tes tâches prioritaires.
            </p>
            {priority.length > 0 && (
              <ul className="m-0 mt-1 list-none p-0">
                {priority.map((l) => (
                  <TaskLine key={keyOf(l)} line={l} today={today} hub={hubName(l.t.hub_id)} announce={setAnnounce} onDone={onDone} />
                ))}
              </ul>
            )}
          </section>
          <div role="group" aria-label="Quelles tâches" className="sticky top-0 z-10 mt-2 flex flex-wrap gap-1 bg-surface py-2">
            {TABS.map((x) => (
              <button
                key={x.id}
                type="button"
                aria-pressed={tab === x.id}
                onClick={() => setTab(x.id)}
                className={`inline-flex min-h-11 items-center gap-1.5 rounded-full px-3 text-libelle font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${
                  tab === x.id ? "bg-encre text-white" : "bg-survol-liste text-encre-douce hover:bg-tuile-lavande"
                }`}
              >
                {x.label}
                {x.id === "overdue" && counts.overdue > 0 && (
                  <span className="rounded-full bg-alerte px-1.5 text-sur-titre font-black text-white">
                    {counts.overdue}
                    <span className="sr-only"> en retard</span>
                  </span>
                )}
                {x.id === "all" && counts.all > 0 && (
                  <span className={`rounded-full px-1.5 text-sur-titre font-black ${tab === "all" ? "bg-white/20 text-white" : "bg-encre/10 text-encre-douce"}`}>
                    {counts.all}
                    <span className="sr-only"> tâches</span>
                  </span>
                )}
              </button>
            ))}
          </div>
          {shown.length === 0 ? (
            <p className="m-0 mt-3 text-courant text-texte-discret">{EMPTY[tab]}</p>
          ) : (
            <ul className="m-0 mt-2 list-none p-0" aria-label={TABS.find((x) => x.id === tab)?.label}>
              {shown.map((l) => (
                <TaskLine key={keyOf(l)} line={l} today={today} hub={hubName(l.kind === "task" ? l.t.hub_id : l.r.hub_id)} announce={setAnnounce} onDone={onDone} />
              ))}
            </ul>
          )}
        </>
      )}
    </div>
  );
}

function TaskLine({ line, today, hub, announce, onDone }: { line: Line; today: string; hub: string | null; announce: (m: string) => void; onDone: () => void }) {
  const tick = useCocher();
  const tickReminder = useCocherRappel();
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, true);
  const id = useId();
  const title = line.kind === "task" ? line.t.title : line.r.title;
  const due = dueOf(line);
  const late = due ? ecartEnJours(due, today) < 0 : false;
  const completable = line.kind === "reminder" || line.t.completable;
  const pending = tick.isPending || tickReminder.isPending;
  const where = [line.kind === "task" ? line.t.project : "Rappel", hub].filter(Boolean).join(" · ");
  const done = () => {
    announce(`« ${title} » est terminée.`);
    onDone();
  };
  const fail = () => {
    cancel();
    announce(`« ${title} » n'a pas pu être cochée. Réessaie.`);
  };
  const complete = () => {
    if (pending || completing) return;
    begin(() => {
      if (line.kind === "task") tick.mutate({ id: line.t.id, hubId: line.t.hub_id, fait: true }, { onSuccess: done, onError: fail });
      else tickReminder.mutate({ id: line.r.id, hubId: line.r.hub_id, fait: true }, { onSuccess: done, onError: fail });
    });
  };
  // Same destinations as « Mes tâches »: React Link for an app path (basename
  // /app), the /ouvrir door only when the task has no React page yet.
  const titleClass = `block text-courant font-bold no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune ${completing ? "text-texte-discret" : "text-encre"} ${flourish.title}`;
  const titleNode =
    line.kind !== "task" ? (
      <b className={`block text-courant font-bold ${flourish.title}`}>{title}</b>
    ) : line.t.lien ? (
      <Link to={line.t.lien} className={titleClass}>
        {title}
      </Link>
    ) : line.t.in_todoset && line.t.project_id ? (
      <Link to={`/projects/${line.t.project_id}/todos/${line.t.id}`} className={titleClass}>
        {title}
      </Link>
    ) : (
      <a href={ouvrirRecording(line.t.id)} className={titleClass}>
        {title}
      </a>
    );
  return (
    <li className={`flex items-start gap-1 border-t border-encre/7 first:border-t-0 ${flourish.row}`}>
      {completable ? (
        <label className="flex h-11 w-11 flex-none cursor-pointer items-center justify-center">
          <input
            type="checkbox"
            checked={completing}
            disabled={pending || completing}
            onChange={complete}
            aria-describedby={`${id}-meta`}
            className={`h-[18px] w-[18px] cursor-pointer accent-vert-action focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${flourish.box}`}
          />
          <span className="sr-only">Terminer « {title} »</span>
        </label>
      ) : (
        <span aria-hidden="true" className="flex h-11 w-11 flex-none items-center justify-center text-texte-discret">•</span>
      )}
      <span className="min-w-0 flex-1 py-2.5">
        {titleNode}
        <small id={`${id}-meta`} className={`${meta} ${late ? "font-bold text-alerte!" : ""}`}>
          {due && dueLabel(due, today)}
          {where && `${due ? " · " : ""}${where}`}
        </small>
      </span>
      {line.kind === "task" && <Promote task={line.t} announce={announce} onDone={onDone} />}
    </li>
  );
}

// The v1 ↑ / ↓ of « Tâches prioritaires » (POST or DELETE /recordings/:id/up_next).
function Promote({ task, announce, onDone }: { task: Tache; announce: (m: string) => void; onDone: () => void }) {
  const move = useMaJournee();
  const inside = task.prioritaire;
  const phrase = inside ? `Retirer « ${task.title} » des tâches prioritaires` : `Mettre « ${task.title} » dans les tâches prioritaires`;
  return (
    <button
      type="button"
      disabled={move.isPending}
      aria-pressed={inside}
      aria-label={phrase}
      title={inside ? "Retirer des tâches prioritaires" : "Mettre dans les tâches prioritaires"}
      onClick={() => {
        if (move.isPending) return;
        move.mutate(
          { id: task.id, hubId: task.hub_id, dedans: !inside },
          {
            onSuccess: () => {
              announce(inside ? `« ${task.title} » est retirée des tâches prioritaires.` : `« ${task.title} » est dans les tâches prioritaires.`);
              onDone();
            },
            onError: () => announce(`« ${task.title} » n'a pas pu changer de place. Réessaie.`),
          },
        );
      }}
      className={`flex h-11 w-11 flex-none items-center justify-center text-base font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${inside ? "text-prune" : "text-texte-discret hover:text-encre"}`}
    >
      <span aria-hidden="true">{inside ? "↓" : "↑"}</span>
    </button>
  );
}
