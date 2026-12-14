import { useId, useMemo, useState, type FormEvent } from "react";
import { useChoix, useCocher, useCocherRappel, useCreerTache, useOuvertes, type Rappel, type Tache } from "../../api/myTasks";
import { useAnnouncer } from "../../lib/announce";
import { ecartEnJours } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { CLASSES_CHAMP } from "../../ui/Champs";
import { classesBouton } from "../../ui/Button";
import { meta } from "./Panel";
import { dueLabel } from "./time";

// « Tâches » of the My Bar (mockup MyBarTaches): the open lines of « Mes
// tâches » (GET /my/tasks), in three tabs that count like the screen: « Pour
// aujourd'hui » is « Ma journée » (overdue, due today, or starred), « En
// retard » is due before today, « Cette semaine » is due in the next seven days.
// Ticking a box completes the line through the gestures of the screen;
// « Ajouter une tâche… » is the quick create of the screen (`QuickTask`), into a
// project's loose to-dos (« Tâches libres ») or as a reminder to oneself.

export type TaskTab = "today" | "overdue" | "week";
type Line = { kind: "task"; t: Tache } | { kind: "reminder"; r: Rappel };

const dueOf = (l: Line) => (l.kind === "task" ? l.t.due_on : l.r.due_on);
const keyOf = (l: Line) => (l.kind === "task" ? `t${l.t.id}` : `r${l.r.id}`);

export function inTab(l: Line, tab: TaskTab, today: string): boolean {
  const due = dueOf(l);
  const gap = due ? ecartEnJours(due, today) : null;
  if (tab === "overdue") return gap !== null && gap < 0;
  if (tab === "week") return gap !== null && gap > 0 && gap <= 7;
  return (gap !== null && gap <= 0) || (l.kind === "task" && l.t.prioritaire);
}

const TABS: { id: TaskTab; label: string }[] = [
  { id: "today", label: "Pour aujourd'hui" },
  { id: "overdue", label: "En retard" },
  { id: "week", label: "Cette semaine" },
];

export function TasksPanel({ onDone }: { onDone: () => void }) {
  const open = useOuvertes();
  const [tab, setTab] = useState<TaskTab>("today");
  const [announce, setAnnounce] = useAnnouncer();
  const today = open.data?.date ?? new Date().toISOString().slice(0, 10);
  const lines: Line[] = useMemo(
    () => [...(open.data?.taches ?? []).map((t) => ({ kind: "task" as const, t })), ...(open.data?.rappels ?? []).map((r) => ({ kind: "reminder" as const, r }))],
    [open.data],
  );
  const counts = Object.fromEntries(TABS.map((x) => [x.id, lines.filter((l) => inTab(l, x.id, today)).length])) as Record<TaskTab, number>;
  const shown = lines.filter((l) => inTab(l, tab, today));
  const several = (open.data?.hubs.length ?? 0) > 1;
  const hubName = (id: number | null) => (several ? (open.data?.hubs.find((h) => h.id === id)?.name ?? null) : null);

  return (
    <>
      <div role="group" aria-label="Quelles tâches" className="mt-3 flex flex-wrap gap-1">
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
          </button>
        ))}
      </div>
      <p role="status" className="sr-only" data-testid="my-bar-tasks-status">
        {announce}
      </p>
      {open.isPending ? (
        <p className={`${meta} mt-3`}>Chargement…</p>
      ) : open.isError ? (
        <p role="alert" className="m-0 mt-3 text-sm text-ton-erreur">
          Impossible de charger tes tâches.
        </p>
      ) : shown.length === 0 ? (
        <p className="m-0 mt-3 text-courant text-texte-discret">{tab === "today" ? "Rien pour aujourd'hui." : tab === "overdue" ? "Rien en retard." : "Rien d'autre cette semaine."}</p>
      ) : (
        <ul className="m-0 mt-2 list-none p-0" aria-label={TABS.find((x) => x.id === tab)?.label}>
          {shown.map((l) => (
            <TaskLine key={keyOf(l)} line={l} today={today} hub={hubName(l.kind === "task" ? l.t.hub_id : l.r.hub_id)} announce={setAnnounce} onDone={onDone} />
          ))}
        </ul>
      )}
      <QuickAdd today={today} dueToday={tab === "today"} announce={setAnnounce} />
    </>
  );
}

function TaskLine({ line, today, hub, announce, onDone }: { line: Line; today: string; hub: string | null; announce: (m: string) => void; onDone: () => void }) {
  const tick = useCocher();
  const tickReminder = useCocherRappel();
  const id = useId();
  const title = line.kind === "task" ? line.t.title : line.r.title;
  const due = dueOf(line);
  const late = due ? ecartEnJours(due, today) < 0 : false;
  const starred = line.kind === "task" && line.t.prioritaire;
  const completable = line.kind === "reminder" || line.t.completable;
  const pending = tick.isPending || tickReminder.isPending;
  const where = [line.kind === "task" ? line.t.project : "Rappel", hub].filter(Boolean).join(" · ");
  const done = () => {
    announce(`« ${title} » est terminée.`);
    onDone();
  };
  const fail = () => announce(`« ${title} » n'a pas pu être cochée. Réessaie.`);
  const complete = () => {
    if (pending) return;
    if (line.kind === "task") tick.mutate({ id: line.t.id, hubId: line.t.hub_id, fait: true }, { onSuccess: done, onError: fail });
    else tickReminder.mutate({ id: line.r.id, hubId: line.r.hub_id, fait: true }, { onSuccess: done, onError: fail });
  };
  const href = line.kind === "task" ? (line.t.lien ?? ouvrirRecording(line.t.id)) : null;
  return (
    <li className="flex items-start gap-1 border-t border-encre/7 first:border-t-0">
      {completable ? (
        <label className="flex h-11 w-11 flex-none cursor-pointer items-center justify-center">
          <input
            type="checkbox"
            checked={false}
            disabled={pending}
            onChange={complete}
            aria-describedby={`${id}-meta`}
            className="h-[18px] w-[18px] cursor-pointer accent-vert-action focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
          />
          <span className="sr-only">Terminer « {title} »</span>
        </label>
      ) : (
        <span aria-hidden="true" className="flex h-11 w-11 flex-none items-center justify-center text-texte-discret">•</span>
      )}
      <span className="min-w-0 flex-1 py-2.5">
        {href ? (
          <a href={href} className="block text-courant font-bold text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune">
            {title}
          </a>
        ) : (
          <b className="block text-courant font-bold">{title}</b>
        )}
        <small id={`${id}-meta`} className={`${meta} ${late ? "font-bold text-alerte!" : ""}`}>
          {starred && <span aria-hidden="true">★ </span>}
          {starred && !due && "Ma journée"}
          {starred && <span className="sr-only"> (dans ma journée)</span>}
          {due && dueLabel(due, today)}
          {where && ` · ${where}`}
        </small>
      </span>
    </li>
  );
}

// The quick create of « Mes tâches » (POST /my/tasks), reduced to one line: a
// title and where it goes. On « Pour aujourd'hui » it is due today, so it shows.
function QuickAdd({ today, dueToday, announce }: { today: string; dueToday: boolean; announce: (m: string) => void }) {
  const choices = useChoix(true);
  const create = useCreerTache();
  const [title, setTitle] = useState("");
  const [where, setWhere] = useState("");
  const [error, setError] = useState<string | null>(null);
  const ids = useId();
  const hubs = choices.data ?? [];
  const several = hubs.length > 1;
  const options = [
    ...hubs.flatMap((h) => h.projects.map((p) => ({ value: `project:${h.id}:${p.id}`, label: `Tâches libres · ${several ? `${h.name} › ` : ""}${p.name}` }))),
    ...hubs.map((h) => ({ value: `reminder:${h.id}`, label: several ? `Rappel pour moi · ${h.name}` : "Rappel pour moi" })),
  ];
  const chosen = where || options[0]?.value || "";

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    if (!title.trim()) return setError("Écris d'abord ce qu'il y a à faire.");
    const [kind, hubId, projectId] = chosen.split(":");
    if (!kind || !hubId) return setError("Choisis où ranger la tâche.");
    setError(null);
    create.mutate(
      {
        hubId: Number(hubId),
        title: title.trim(),
        destination: kind === "project" ? "project" : "reminder",
        project_id: kind === "project" ? Number(projectId) : null,
        due_on: dueToday ? today : null,
      },
      {
        onSuccess: (r) => {
          setTitle("");
          announce(r.message);
        },
        onError: () => setError("La tâche n'a pas pu être ajoutée. Réessaie dans un instant."),
      },
    );
  };

  return (
    <form onSubmit={submit} className="mt-3 flex flex-col gap-2" aria-label="Ajouter une tâche">
      <div className="flex items-center gap-2">
        <label htmlFor={`${ids}-title`} className="sr-only">
          Ajouter une tâche
        </label>
        <input
          id={`${ids}-title`}
          value={title}
          onChange={(e) => setTitle(e.target.value)}
          placeholder="Ajouter une tâche…"
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${ids}-error` : undefined}
          className={`${CLASSES_CHAMP} h-11! min-w-0 flex-1 rounded-full! px-4!`}
        />
        <button type="submit" disabled={create.isPending} className={`${classesBouton("primary")} h-11! pr-4!`}>
          Ajouter
        </button>
      </div>
      {options.length > 0 && (
        <div className="flex items-center gap-2">
          <label htmlFor={`${ids}-where`} className="m-0 flex-none text-sur-titre font-black uppercase tracking-[0.07em] text-texte-discret">
            Dans
          </label>
          <select id={`${ids}-where`} value={chosen} onChange={(e) => setWhere(e.target.value)} className={`${CLASSES_CHAMP} h-11! min-w-0 flex-1`}>
            {options.map((o) => (
              <option key={o.value} value={o.value}>
                {o.label}
              </option>
            ))}
          </select>
        </div>
      )}
      {error && (
        <p id={`${ids}-error`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </form>
  );
}
