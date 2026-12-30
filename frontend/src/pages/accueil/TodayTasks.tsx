import { useId, useRef, useState } from "react";
import type { Home, HomeTask } from "../../api/home";
import { useCocher } from "../../api/myTasks";
import { useAnnouncer } from "../../lib/announce";
import { ecartEnJours, echeance } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { classesBouton, FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { Chip, type TonPastille } from "../../ui/Chip";
import { Icon } from "../../ui/Icon";
import { TextLink } from "../../ui/Navigation";
import { NouvelleTache } from "../MesTachesGestes";
import { CardHead, homeCard, HubPill, line, muted, plural } from "./parts";

// « À faire aujourd'hui »: at most five tasks (late, due today, then the starred
// ones), ticked in place. A ticked task keeps its line, struck through, until the
// page is left: a slip of the finger is undone by a second tap.

const MAX = 5;
type Ticked = { task: HomeTask; index: number; done: boolean };

// The lines ticked here stay where they were; what the server now sends fills the rest.
export function mergeTicked(fromServer: HomeTask[], ticked: Ticked[]): { task: HomeTask; done: boolean }[] {
  const ids = new Set(ticked.map((t) => t.task.id));
  const lines = fromServer
    .filter((t) => !ids.has(t.id))
    .slice(0, Math.max(0, MAX - ticked.length))
    .map((task) => ({ task, done: false }));
  for (const t of [...ticked].sort((a, b) => a.index - b.index)) lines.splice(t.index, 0, { task: t.task, done: t.done });
  return lines;
}

export function TodayTasks({ home, hubName }: { home: Home; hubName: (id: number | null) => string | null }) {
  const actions = home.agir;
  const fromServer = actions?.taches_du_jour ?? [];
  const tick = useCocher();
  const [ticked, setTicked] = useState<Ticked[]>([]);
  const [failure, setFailure] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [message, announce] = useAnnouncer();
  const formId = useId();
  const newTask = useRef<HTMLButtonElement>(null);

  const lines = mergeTicked(fromServer, ticked);
  // Open tasks that are not on a line. The lines ticked here have left the server's
  // count once it has been read again.
  const shownIds = new Set(lines.map((l) => l.task.id));
  const others = (actions?.autres_taches ?? 0) + fromServer.filter((t) => !shownIds.has(t.id)).length;

  const mark = (task: HomeTask, index: number, done: boolean) =>
    setTicked((all) => (all.some((t) => t.task.id === task.id) ? all.map((t) => (t.task.id === task.id ? { ...t, done } : t)) : [...all, { task, index, done }]));

  const toggle = (task: HomeTask, index: number, done: boolean) => {
    if (tick.isPending) return;
    setFailure(null);
    mark(task, index, done);
    tick.mutate(
      { id: task.id, hubId: task.hub_id, fait: done },
      {
        onSuccess: () => announce(done ? `« ${task.title} » est terminée.` : `« ${task.title} » est rouverte.`),
        onError: () => {
          mark(task, index, !done);
          setFailure(`« ${task.title} » n'a pas pu être ${done ? "cochée" : "rouverte"}. Réessaie.`);
        },
      },
    );
  };

  const addButton = (
    <button
      ref={newTask}
      type="button"
      aria-expanded={creating}
      aria-controls={creating ? formId : undefined}
      aria-label="Nouvelle tâche"
      onClick={() => setCreating((v) => !v)}
      className={`${classesBouton("secondary")} px-4! text-courant! max-md:h-11`}
    >
      <span aria-hidden="true">+</span> Tâche
    </button>
  );

  return (
    <Card className={homeCard} data-testid="home-today-tasks" aria-label={lines.length === 0 ? "Tes tâches" : undefined} aria-labelledby={lines.length > 0 ? "t-today" : undefined}>
      {lines.length > 0 ? (
        <CardHead id="t-today" title="À faire aujourd'hui">
          {addButton}
        </CardHead>
      ) : (
        <div className="flex flex-wrap items-center justify-between gap-3 pb-2">
          <p className="m-0 text-corps text-texte-discret">Rien d'urgent. Profite de ta journée.</p>
          {addButton}
        </div>
      )}
      {creating && (
        <div className="mb-4">
          <NouvelleTache
            id={formId}
            annoncer={announce}
            onFermer={() => {
              newTask.current?.focus();
              setCreating(false);
            }}
          />
        </div>
      )}
      <p role="status" className="sr-only">
        {message}
      </p>
      {failure && (
        <p role="alert" className="m-0 mb-2 text-secondaire font-bold text-ton-erreur">
          {failure}
        </p>
      )}
      {lines.length > 0 && (
        <ul className="m-0 list-none p-0">
          {lines.map(({ task, done }, i) => (
            <TaskLine key={task.id} task={task} done={done} today={home.date} hub={hubName(task.hub_id)} onToggle={() => toggle(task, i, !done)} />
          ))}
        </ul>
      )}
      <p className={`${muted} flex flex-wrap items-center gap-x-1 text-courant! ${line}`}>
        {others > 0 && `Et ${others} ${plural(others, "autre tâche ouverte", "autres tâches ouvertes")}.`}
        <TextLink to="/my/tasks" className="inline-flex min-h-11 items-center">
          Mes tâches
        </TextLink>
      </p>
    </Card>
  );
}

function dueTag(task: HomeTask, done: boolean, today: string): { tone: TonPastille; label: string; late?: boolean } {
  if (done) return { tone: "success", label: "Fait" };
  if (!task.due_on) return { tone: "info", label: "Suivie" };
  const gap = ecartEnJours(task.due_on, today);
  return { tone: gap < 0 ? "danger" : gap === 0 ? "warning" : "info", label: echeance(task.due_on, today), late: gap < 0 };
}

function TaskLine({ task, done, today, hub, onToggle }: { task: HomeTask; done: boolean; today: string; hub: string | null; onToggle: () => void }) {
  const tag = dueTag(task, done, today);
  return (
    <li className={`flex items-center gap-3 py-2.5 ${line}`}>
      {task.completable !== false ? (
        // 44 px under the finger, 24 px drawn.
        <button type="button" role="checkbox" aria-checked={done} aria-label={`« ${task.title} » est faite`} onClick={onToggle} className={`group -m-2.5 inline-flex size-11 flex-none cursor-pointer items-center justify-center rounded-lg ${FOCUS}`}>
          <span
            aria-hidden="true"
            className={`inline-flex size-6 items-center justify-center rounded-icone border-2 text-white ${done ? "task-completing-box border-vert-action bg-vert-action" : "border-filet-champ bg-white group-hover:border-vert-action"}`}
          >
            {done && <Icon name="check" size={15} />}
          </span>
        </button>
      ) : (
        // A card moves along its board: it has no box to tick.
        <span aria-hidden="true" className="inline-flex size-6 flex-none items-center justify-center text-texte-discret">
          •
        </span>
      )}
      <span className="min-w-0 flex-1">
        <a href={ouvrirRecording(task.id)} className={`block text-corps font-bold leading-snug [overflow-wrap:anywhere] ${done ? "text-texte-discret line-through" : "text-encre no-underline hover:underline"} ${FOCUS}`}>
          {task.title}
        </a>
        {(task.project || hub) && (
          <span className={`${muted} block`}>
            {task.project}
            <HubPill name={hub} />
          </span>
        )}
      </span>
      <Chip tone={tag.tone} className="flex-none">
        {tag.late && <span className="sr-only">En retard : </span>}
        {tag.label}
      </Chip>
    </li>
  );
}
