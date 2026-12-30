import { useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent, type ReactNode } from "react";
import { LecteurNoteVocale, NoteDuComposer, noteEnAttente, useNoteVocale } from "../messagerie/Pieces";
import { GestesDeLElement } from "./GestesDeLElement";
import { Link, useLocation, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { CommentCard } from "../../components/CommentCard";
import { useAtteindreLeCommentaire } from "../../lib/atteindreLeCommentaire";
import {
  useAddSubtask,
  useArchiveTodo,
  useCommentTodo,
  useCopyTodo,
  useFollowTodo,
  useMoveTodo,
  useNestTodo,
  useUpNextTodo,
  projectTodoKey,
  useProjectTodo,
  useTodoDestinations,
  useTrashSubtask,
  useTrashTodo,
  useUpdateTodo,
  type Person,
  type ProjectTodo,
  type TodoFields,
  type TodoSubtask,
  type TodoUpdateResult,
} from "../../api/projectTodo";
import { dateLongue, FUSEAU } from "../../lib/dates";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { References } from "./FilDuRecording";
import { LienCorbeille } from "./LienCorbeille";
import { COLLECTIF, ecranDesTaches, estCollectif, pagesDuSeau, seauDeLaRoute, type Seau } from "./seauDesTaches";
import { envoyerFichier } from "../../api/envoiDirect";
import { Avatar } from "../../ui/Avatar";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { ListeCherchable } from "../../ui/ListeCherchable";
import { ChoixPersonnes } from "../academy/Reglages";
import { EditeurDocument, type EditeurHandle } from "../messagerie/EditeurRiche";
import { corpsVide, texteDe } from "../messagerie/riche";
import { useAlertText } from "../../lib/announce";
import { DEPUIS_ACADEMY, TACHES_ACADEMY, useDepuisAcademy } from "./depuisAcademy";

// Le seau de la tâche : son projet, ou la section « Tâches » du collectif.
const seauDe = (data: ProjectTodo): Seau => (data.project.collectif ? COLLECTIF : data.project.id);

// The page of one to-do, after v1 (todos/show): title, completion, who added
// it, assignees, « Quand c'est fait », due date, recurrence, notes, subtasks,
// subscribers and comments; then move, copy and trash. Here everything
// is read and written except what stays in the old version (one link at the
// foot of the page): voice notes, and editing, trashing or reacting to a comment.

// Focus moves once React has committed: a trigger swapped by the reload is the
// new one, never a node already gone (focus would fall to <body>).
function useFocusAfterRender() {
  const [n, setN] = useState(0);
  const target = useRef<() => HTMLElement | null | undefined>(() => null);
  useEffect(() => {
    if (n) target.current()?.focus();
  }, [n]);
  return (get: () => HTMLElement | null | undefined) => {
    target.current = get;
    setN((x) => x + 1);
  };
}

const focus = "focus-visible:outline-2 focus-visible:outline-prune";
const button = `inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold md:min-h-9 ${focus}`;
const primary = `${button} bg-encre text-white hover:bg-encre-douce aria-disabled:opacity-60`;
const secondary = `${button} bg-white text-encre ring-1 ring-inset ring-encre/14 aria-disabled:opacity-60`;
const quiet = `inline-flex min-h-11 items-center px-2 text-sm text-texte-discret underline ${focus}`;
const field = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base text-encre sm:text-[15px] ${focus}`;
const label = "text-sm font-bold text-encre-douce";

// ActionText's rendered HTML, in the app's typography. Its headings already
// arrive below the page's (h2 in the notes, h3 in a comment).
const richText =
  "min-w-0 text-[15px] leading-relaxed text-encre [overflow-wrap:anywhere] [&_a]:font-bold [&_a]:text-prune [&_a]:underline [&_blockquote]:border-l-4 [&_blockquote]:border-encre/10 [&_blockquote]:pl-3 [&_h2]:text-lg [&_h2]:font-bold [&_h3]:font-bold [&_img]:h-auto [&_img]:max-w-full [&_li]:my-0.5 [&_ol]:list-decimal [&_ol]:pl-6 [&_p]:my-2 [&_pre]:overflow-x-auto [&_pre]:rounded-lg [&_pre]:bg-fond-vide [&_pre]:p-3 [&_ul]:list-disc [&_ul]:pl-6";

// « 19 juil. 2026 à 14:05 », in Brussels like the rest of the app.
const dateAndTime = (iso: string) => {
  const d = new Date(iso);
  const day = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(d);
  const time = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(d);
  return `${day} à ${time}`;
};
const dayOf = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric", timeZone: FUSEAU }).format(new Date(iso));

const names = (people: Person[]) => people.map((p) => p.name).join(", ");

// A refusal the page can explain; anything else gets the gesture's own sentence.
function failure(e: unknown, fallback: string) {
  if (e instanceof ApiError) {
    if (e.code === "read_only_project") return "Tu lis ce projet sans pouvoir y écrire.";
    if (e.code === "not_movable" || e.code === "not_copyable") return "Cette tâche ne peut pas aller là.";
    if (e.status === 404) return "Cette tâche n'existe plus, ou tu n'y as plus accès.";
  }
  return fallback;
}

type Announce = (t: string) => void;
type Ctx = {
  data: ProjectTodo;
  announce: Announce;
  writable: boolean;
  hubId: number;
  heading: React.RefObject<HTMLHeadingElement | null>;
  // Ouverte depuis Academy › Tâches (`?depuis=academy`) : les retours y reviennent et les liens voisins le gardent.
  depuisAcademy: boolean;
};

// `enModale` : ouverte dans la modale de la section « Tâches » du collectif (TachesCartes.tsx), qui porte
// le retour à la liste, la tâche voisine et la fermeture : le fil d'Ariane s'efface.
export function TodoDetail({ enModale = false }: { enModale?: boolean } = {}) {
  const { id, todoId } = useParams();
  // Sans `id` dans la route (/tasks/todos/:todoId) : la section « Tâches » du collectif.
  const seau = seauDeLaRoute(id);
  const projectId: Seau = estCollectif(seau) ? COLLECTIF : Number(id);
  const tId = Number(todoId);
  const valid = (estCollectif(projectId) || (Number.isInteger(projectId) && Number(projectId) > 0)) && Number.isInteger(tId) && tId > 0;
  const query = useProjectTodo(projectId, tId);
  const heading = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const [announcement, setAnnouncement] = useState("");

  // Empty first: the same sentence twice in a row is read again.
  const timer = useRef<number | undefined>(undefined);
  const announce: Announce = (t) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  };
  useEffect(() => () => window.clearTimeout(timer.current), []);

  // Arriving from a move to another project: say where the to-do went.
  // Once the page is there, focus goes to its title (not left on <body>).
  const location = useLocation();
  const arrived = useRef<string | null>(null);
  useEffect(() => {
    const said = (location.state as { annonce?: string } | null)?.annonce;
    if (!said || !data || arrived.current === location.key) return;
    arrived.current = location.key;
    announce(said);
    heading.current?.focus();
  }, [location.key, location.state, data]);

  // Data already shown stays if a reload fails.
  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  const depuisAcademy = useDepuisAcademy();
  const back = depuisAcademy ? TACHES_ACADEMY : ecranDesTaches(projectId);
  const suite = depuisAcademy ? DEPUIS_ACADEMY : "";

  return (
    <div className={`flex flex-col gap-5 pb-10 ${enModale ? "" : "max-w-[860px]"}`}>
      {!enModale && (
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm print:hidden">
        <Link
          to={valid || depuisAcademy ? back : "/projects"}
          className={`inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline ${focus}`}
        >
          <span aria-hidden="true">←</span>
          {depuisAcademy ? "Academy › Tâches" : data ? data.todoset.title : "Tâches"}
        </Link>
        {data && (
          <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">
            {!data.project.collectif && data.project.name}
            {data.list && (
              <>
                {" · "}
                <Link to={`${pagesDuSeau(seauDe(data))}/todolists/${data.list.id}${suite}`} className={`inline-flex min-h-11 items-center text-encre-douce underline hover:text-encre ${focus}`}>
                  {data.list.title}
                </Link>
              </>
            )}
            {data.group && ` › ${data.group.title}`}
          </span>
        )}
      </nav>
      )}

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {notFound ? (
        <>
          <h1 ref={heading} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Tâche introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Cette tâche est introuvable, ou tu n'y as pas accès.{" "}
            <Link to={valid || depuisAcademy ? back : "/projects"} className={`font-bold text-prune underline ${focus}`}>
              {depuisAcademy ? "Voir les tâches d'Academy" : valid ? (estCollectif(projectId) ? "Voir les tâches" : "Voir les tâches du projet") : "Voir les projets"}
            </Link>
          </p>
          {valid && !estCollectif(projectId) && <LienCorbeille projetId={Number(projectId)} classe={quiet} />}
        </>
      ) : data ? (
        <Page key={data.todo.id} data={data} heading={heading} announce={announce} depuisAcademy={depuisAcademy} />
      ) : query.isError ? (
        <>
          <h1 ref={heading} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Tâche
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la tâche.</p>
            <button type="button" onClick={() => void query.refetch().finally(() => heading.current?.focus())} className={primary}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de la tâche…
        </p>
      )}
    </div>
  );
}

function Page({
  data,
  heading,
  announce,
  depuisAcademy,
}: {
  data: ProjectTodo;
  heading: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  depuisAcademy: boolean;
}) {
  const ctx: Ctx = { data, announce, writable: data.project.writable, hubId: data.project.hub_id, heading, depuisAcademy };
  const suite = depuisAcademy ? DEPUIS_ACADEMY : "";
  const { todo } = data;
  const creator = todo.creator?.name ?? "Quelqu'un";
  return (
    <>
      {ctx.writable && <Gestures ctx={ctx} />}

      <article className="carte-page rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        <div className="flex flex-wrap items-center gap-2 text-sm">
          {todo.status === "archived" && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivée</span>}
          {data.parent_todo && (
            <span className="text-texte-discret">
              Sous-tâche de{" "}
              <Link to={`${pagesDuSeau(seauDe(data))}/todos/${data.parent_todo.id}${suite}`} className={`font-bold text-prune underline ${focus}`}>
                {data.parent_todo.title}
              </Link>
            </span>
          )}
          {todo.recurrence?.role === "instance" && todo.recurrence.series && (
            <span className="text-texte-discret" data-testid="todo-instance-series">
              Occurrence de{" "}
              <Link to={`${pagesDuSeau(seauDe(data))}/todos/${todo.recurrence.series.id}${suite}`} className={`font-bold text-prune underline ${focus}`}>
                {todo.recurrence.series.title}
              </Link>
              {todo.recurrence.label && <span className="text-texte-discret"> · {todo.recurrence.label}</span>}
            </span>
          )}
        </div>

        <Title ctx={ctx} heading={heading} />

        <div className="mt-3 flex flex-wrap items-center gap-3 text-sm">
          <Completion ctx={ctx} />
          <span className="inline-flex flex-wrap items-center gap-x-1.5 text-texte-discret">
            Ajoutée par
            <span aria-hidden="true">
              <Avatar name={creator} size={20} />
            </span>
            <span className="font-bold text-encre">{creator}</span>
            le <time dateTime={todo.created_at}>{dayOf(todo.created_at)}</time>
          </span>
        </div>
        {todo.completed && todo.completed_at && (
          <p className="m-0 mt-2 text-sm text-texte-discret">
            Accomplie {todo.completer ? `par ${todo.completer.name} ` : ""}le <time dateTime={todo.completed_at}>{dateAndTime(todo.completed_at)}</time>
          </p>
        )}

        <dl className="m-0 mt-4 flex flex-col gap-1 sm:mt-6 sm:gap-5">
          <PeopleField ctx={ctx} kind="assignees" />
          <PeopleField ctx={ctx} kind="completion_watchers" />
          <DueDate ctx={ctx} />
          <Repeat ctx={ctx} />
          <Notes ctx={ctx} />
        </dl>

        {todo.recurrence?.role === "series" && todo.recurrence.instances.length > 0 && (
          <section aria-labelledby="t-occurrences" className="mt-6">
            <h2 id="t-occurrences" className="m-0 text-base font-bold text-encre">
              Occurrences
            </h2>
            <ul className="m-0 mt-2 flex list-none flex-col p-0">
              {todo.recurrence.instances.map((o) => (
                <li key={o.id} className="flex flex-wrap items-center gap-x-2 text-[15px]">
                  <Link
                    to={`${pagesDuSeau(seauDe(data))}/todos/${o.id}${suite}`}
                    className={`inline-flex min-h-11 items-center underline ${o.completed ? "text-texte-discret" : "text-encre"} ${focus}`}
                  >
                    {o.title}
                  </Link>
                  {o.due_on && <span className="text-sm text-texte-discret">{dateLongue(o.due_on)}</span>}
                  {o.completed && <span className="text-sm text-ton-succes">accomplie</span>}
                </li>
              ))}
            </ul>
          </section>
        )}

        <Subtasks ctx={ctx} />
        <Subscribers ctx={ctx} />
      </article>

      <GestesDeLElement recordingId={todo.id} hubId={ctx.hubId} annoncer={ctx.announce} nom="cette tâche" />

      <Comments ctx={ctx} />
    </>
  );
}

function Row({ term, children }: { term: string; children: ReactNode }) {
  return (
    // Sur mobile, libellé à gauche et valeur + geste sur la même ligne : la fiche tient sur un écran.
    // Un champ vide qu'on peut remplir n'y montre que son geste (« Prévenir ces personnes »…).
    <div className="grid grid-cols-[6.5rem_1fr] items-start gap-x-3 sm:grid-cols-[10rem_1fr] sm:gap-4">
      <dt className="flex min-h-11 items-center text-sm font-bold text-encre-douce sm:block sm:min-h-0 sm:pt-2.5">{term}</dt>
      <dd className="m-0 flex min-h-11 min-w-0 flex-row flex-wrap items-center gap-x-3 gap-y-1 max-sm:[&>button]:px-0 max-sm:[&>p]:flex max-sm:[&>p]:min-h-11 max-sm:[&>p]:items-center max-sm:[&>p]:pt-0 sm:min-h-0 sm:flex-col sm:items-start sm:gap-2">{children}</dd>
    </div>
  );
}

// v1 flash `todos.assignee_away` (#823): the assignment holds, it is only said.
function awayText(away: NonNullable<TodoUpdateResult["absent_assignees"]>) {
  const who = away.map((a) => a.name).join(", ");
  if (away.length > 1) return `${who} sont absent·es.`;
  const back = away[0]?.back_on;
  return back ? `${who} est absent·e, de retour le ${dateLongue(back).toLowerCase()}.` : `${who} est absent·e.`;
}

// Every field edit goes through PATCH /todos/:id; it answers who is away.
function useSave(ctx: Ctx) {
  const update = useUpdateTodo(seauDe(ctx.data), ctx.data.todo.id);
  const save = (fields: TodoFields, done: string, onOk?: () => void, onFail?: (t: string) => void) =>
    update.mutate(
      { hubId: ctx.hubId, fields },
      {
        onSuccess: (r: TodoUpdateResult) => {
          const away = r?.absent_assignees ?? [];
          ctx.announce(away.length ? `${done} ${awayText(away)}` : done);
          onOk?.();
        },
        onError: (e) => onFail?.(failure(e, "Rien n'a été enregistré. Réessaie.")),
      },
    );
  return { save, pending: update.isPending };
}

function Title({ ctx, heading }: { ctx: Ctx; heading: React.RefObject<HTMLHeadingElement | null> }) {
  const focusLater = useFocusAfterRender();
  const { todo } = ctx.data;
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState(todo.title);
  const [error, setError, alertKey] = useAlertText();
  const trigger = useRef<HTMLButtonElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const skipBlur = useRef(false);
  const { save, pending } = useSave(ctx);
  useEffect(() => {
    if (!editing) return;
    const field = input.current;
    field?.focus();
    field?.select();
  }, [editing]);

  const beginEdit = () => {
    setValue(todo.title);
    setError(null);
    setEditing(true);
  };
  const close = (toHeading = false) => {
    setEditing(false);
    setError(null);
    focusLater(() => (toHeading ? heading.current : (trigger.current ?? heading.current)));
  };
  const commit = (toHeading = true) => {
    if (pending) return;
    const clean = value.trim();
    if (!clean) {
      setError("Le titre ne peut pas être vide.");
      input.current?.focus();
      return;
    }
    if (clean === todo.title) {
      close(toHeading);
      return;
    }
    save({ title: clean }, "Titre enregistré.", () => close(toHeading), (message) => {
      setError(message);
      input.current?.focus();
    });
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    skipBlur.current = true;
    commit(true);
  };

  if (editing) {
    return (
      <form onSubmit={submit} className="mt-2 flex flex-col gap-2" noValidate>
        <label htmlFor="todo-title" className={label}>
          Titre de la tâche
        </label>
        <input
          ref={input}
          id="todo-title"
          value={value}
          onChange={(e) => setValue(e.target.value)}
          onBlur={() => {
            if (skipBlur.current) {
              skipBlur.current = false;
              return;
            }
            commit(true);
          }}
          onKeyDown={(e) => {
            if (e.key === "Escape") {
              e.preventDefault();
              skipBlur.current = true;
              setValue(todo.title);
              close();
            }
          }}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? "todo-title-error" : undefined}
          className={`${field} text-lg font-bold`}
        />
        {error && (
          <p id="todo-title-error" key={alertKey} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
        <div className="flex flex-wrap gap-2">
          {/* preventDefault keeps focus so blur does not race the click. */}
          <button type="submit" aria-disabled={pending || undefined} onMouseDown={(e) => e.preventDefault()} className={primary}>
            {pending ? "Enregistrement…" : "Enregistrer"}
          </button>
          <button
            type="button"
            onMouseDown={(e) => e.preventDefault()}
            onClick={() => {
              skipBlur.current = true;
              setValue(todo.title);
              close();
            }}
            className={secondary}
          >
            Annuler
          </button>
        </div>
      </form>
    );
  }
  return (
    <div className="mt-2 flex flex-col items-start gap-x-3 gap-y-1 sm:flex-row sm:flex-wrap">
      <h1
        ref={heading}
        tabIndex={-1}
        onDoubleClick={ctx.writable ? beginEdit : undefined}
        className={`m-0 w-full min-w-0 sm:w-auto sm:flex-[1_1_14rem] text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight [overflow-wrap:anywhere] focus:outline-none ${ctx.writable ? "cursor-text" : ""} ${todo.completed ? "text-texte-discret" : "text-encre"}`}
      >
        {todo.title}
      </h1>
      {ctx.writable && (
        <button ref={trigger} type="button" onClick={beginEdit} className={`${quiet} print:hidden`}>
          Modifier le libellé
        </button>
      )}
    </div>
  );
}

function Completion({ ctx }: { ctx: Ctx }) {
  const { todo } = ctx.data;
  const { save, pending } = useSave(ctx);
  const [error, setError, alertKey] = useAlertText();
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, false);
  const done = todo.completed || completing;
  const box = (
    <span
      aria-hidden="true"
      className={`flex h-5 w-5 items-center justify-center rounded border-2 text-xs font-black ${done ? "border-ton-succes/40 bg-ton-succes text-white" : "border-filet-champ"} ${flourish.box}`}
    >
      {done ? "✓" : ""}
    </span>
  );
  const pill = `inline-flex min-h-11 items-center gap-2 rounded-xl border px-3.5 font-bold ${done ? "border-ton-succes/40 bg-tuile-pousse text-ton-succes" : "border-encre/20 text-encre-douce"}`;

  // A series is the schedule, not the work: it does not tick (v1 #601).
  if (todo.recurrence?.role === "series") {
    return (
      <span className="inline-flex min-h-11 items-center gap-2 rounded-xl border border-prune/20 bg-tuile-lavande px-3.5 font-bold text-prune">
        <span aria-hidden="true">↻</span>
        {todo.recurrence.label ?? "Tâche récurrente"}
      </span>
    );
  }
  if (!ctx.writable) {
    return (
      <span className={pill}>
        {box}
        {todo.completed ? "Tâche accomplie" : "Tâche à faire"}
      </span>
    );
  }
  return (
    <span className={`inline-flex flex-col gap-1 ${flourish.row}`}>
      <button
        type="button"
        aria-pressed={done}
        aria-disabled={pending || completing || undefined}
        aria-describedby={error ? "todo-completion-error" : undefined}
        onClick={() => {
          if (pending || completing) return;
          setError(null);
          if (todo.completed) {
            save({ completed: false }, "Tâche rouverte.", () => cancel(), (m) => {
              cancel();
              setError(m);
            });
            return;
          }
          begin(() =>
            save({ completed: true }, "Tâche accomplie.", () => cancel(), (m) => {
              cancel();
              setError(m);
            }),
          );
        }}
        className={`${pill} ${focus} aria-disabled:opacity-60`}
      >
        {box}
        <span className={flourish.title}>{todo.completed || completing ? "Tâche accomplie" : "Marquer comme accomplie"}</span>
      </button>
      {error && (
        <span id="todo-completion-error" key={alertKey} role="alert" className="text-sm font-bold text-alerte">
          {error}
        </span>
      )}
    </span>
  );
}

const PEOPLE_FIELDS = {
  assignees: {
    field: "assignee_ids",
    term: "Assignée à",
    empty: "Personne",
    add: "Assigner des personnes",
    help: "Les personnes du projet. Chacune retrouve la tâche dans « Mes tâches ».",
    done: "Assignation enregistrée.",
  },
  completion_watchers: {
    field: "completion_watcher_ids",
    term: "Quand c'est fait",
    empty: "Personne n'est prévenu",
    add: "Prévenir ces personnes",
    help: "Ces personnes reçoivent une notification quand la tâche est accomplie.",
    done: "Personnes à prévenir enregistrées.",
  },
} as const;

function PeopleField({ ctx, kind }: { ctx: Ctx; kind: "assignees" | "completion_watchers" }) {
  const focusLater = useFocusAfterRender();
  const words = PEOPLE_FIELDS[kind];
  const current = ctx.data.todo[kind];
  const [editing, setEditing] = useState(false);
  const [chosen, setChosen] = useState<number[]>([]);
  const [error, setError, alertKey] = useAlertText();
  const trigger = useRef<HTMLButtonElement>(null);
  const zone = useRef<HTMLDivElement>(null);
  const { save, pending } = useSave(ctx);
  // Someone already chosen but no longer in the project stays offered, so
  // saving does not drop them silently.
  const offered = [...ctx.data.people, ...current.filter((p) => p.id && !ctx.data.people.some((q) => q.id === p.id)).map((p) => ({ id: p.id!, name: p.name }))];

  useEffect(() => {
    if (editing) zone.current?.querySelector<HTMLInputElement>("input")?.focus();
  }, [editing]);
  const close = () => {
    setEditing(false);
    setError(null);
    focusLater(() => trigger.current ?? ctx.heading.current);
  };

  return (
    <Row term={words.term}>
      {current.length > 0 ? (
        <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
          {current.map((p, i) => (
            <li key={p.id ?? i} className="inline-flex items-center gap-1.5 rounded-full bg-tuile-lavande px-2.5 py-1 text-sm text-encre">
              <span aria-hidden="true">
                <Avatar name={p.name} size={20} />
              </span>
              {p.name}
            </li>
          ))}
        </ul>
      ) : (
        <p className={`m-0 pt-2.5 text-[15px] text-texte-discret ${ctx.writable ? "max-sm:hidden!" : ""}`}>{words.empty}</p>
      )}
      {ctx.writable &&
        (editing ? (
          <div ref={zone} className="flex w-full flex-col gap-2 rounded-xl border border-encre/10 bg-fond-vide/50 p-3">
            <ChoixPersonnes
              titre={words.term}
              aideTexte={words.help}
              proposables={offered.map((p) => ({ id: p.id, nom: p.name }))}
              choisis={chosen}
              onChange={setChosen}
            />
            {error && (
              <p key={alertKey} role="alert" className="m-0 text-sm font-bold text-alerte">
                {error}
              </p>
            )}
            <div className="flex flex-wrap gap-2">
              <button
                type="button"
                aria-disabled={pending || undefined}
                onClick={() => {
                  if (pending) return;
                  setError(null);
                  save({ [words.field]: chosen } as TodoFields, words.done, close, setError);
                }}
                className={primary}
              >
                {pending ? "Enregistrement…" : "Enregistrer"}
              </button>
              <button type="button" onClick={close} className={secondary}>
                Annuler
              </button>
            </div>
          </div>
        ) : (
          <button
            ref={trigger}
            type="button"
            onClick={() => {
              setChosen(current.flatMap((p) => (p.id ? [p.id] : [])));
              setEditing(true);
            }}
            className={`${quiet} print:hidden`}
          >
            {current.length > 0 ? (
              <>
                Modifier <span className="sr-only">: {words.term}</span>
              </>
            ) : (
              words.add
            )}
          </button>
        ))}
    </Row>
  );
}

function DueDate({ ctx }: { ctx: Ctx }) {
  const focusLater = useFocusAfterRender();
  const { todo } = ctx.data;
  const [editing, setEditing] = useState(false);
  const [value, setValue] = useState(todo.due_on ?? "");
  const [error, setError, alertKey] = useAlertText();
  const trigger = useRef<HTMLButtonElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const { save, pending } = useSave(ctx);
  useEffect(() => {
    if (editing) input.current?.focus();
  }, [editing]);
  const close = () => {
    setEditing(false);
    setError(null);
    focusLater(() => trigger.current ?? ctx.heading.current);
  };
  const send = (due: string) => {
    if (pending) return;
    setError(null);
    save({ due_on: due }, due ? `Échéance : ${dateLongue(due).toLowerCase()}.` : "Échéance retirée.", close, setError);
  };

  return (
    <Row term="Échéance">
      {!editing && <p className="m-0 pt-2.5 text-[15px] text-encre">{todo.due_on ? dateLongue(todo.due_on) : "Aucune"}</p>}
      {ctx.writable &&
        (editing ? (
          <form
            onSubmit={(e) => {
              e.preventDefault();
              send(value);
            }}
            className="flex flex-wrap items-end gap-2"
            noValidate
          >
            <label className="flex flex-col gap-1">
              <span className={label}>Date d'échéance</span>
              <input
                ref={input}
                type="date"
                value={value}
                onChange={(e) => setValue(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Escape") {
                    e.preventDefault();
                    close();
                  }
                }}
                className={`${field} w-auto`}
              />
            </label>
            <button type="submit" aria-disabled={pending || undefined} className={primary}>
              Enregistrer
            </button>
            {todo.due_on && (
              <button type="button" onClick={() => send("")} className={secondary}>
                Retirer l'échéance
              </button>
            )}
            <button type="button" onClick={close} className={secondary}>
              Annuler
            </button>
            {error && (
              <p key={alertKey} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
                {error}
              </p>
            )}
          </form>
        ) : (
          <button
            ref={trigger}
            type="button"
            onClick={() => {
              setValue(todo.due_on ?? "");
              setEditing(true);
            }}
            className={`${quiet} print:hidden`}
          >
            {todo.due_on ? (
              <>
                Modifier <span className="sr-only">l'échéance</span>
              </>
            ) : (
              "Poser une échéance"
            )}
          </button>
        ))}
    </Row>
  );
}

// « Répéter » (v1 todos/show): the rule of a series, changed from here. Offered with a due date (the
// anchor) and never on an occurrence (the schedule belongs to the series); a reader only sees the rule.
function Repeat({ ctx }: { ctx: Ctx }) {
  const focusLater = useFocusAfterRender();
  const { todo } = ctx.data;
  const repeat = todo.repeat;
  const [editing, setEditing] = useState(false);
  const [rule, setRule] = useState(repeat?.rule ?? "none");
  const [until, setUntil] = useState(repeat?.until ?? "");
  const [error, setError, alertKey] = useAlertText();
  const trigger = useRef<HTMLButtonElement>(null);
  const select = useRef<HTMLSelectElement>(null);
  const ids = { rule: useId(), until: useId() };
  const { save, pending } = useSave(ctx);
  useEffect(() => {
    if (editing) select.current?.focus();
  }, [editing]);
  const series = todo.recurrence?.role === "series";
  if (!repeat && !series) return null;

  const close = () => {
    setEditing(false);
    setError(null);
    focusLater(() => trigger.current ?? ctx.heading.current);
  };
  const open = () => {
    setRule(repeat?.rule ?? "none");
    setUntil(repeat?.until ?? "");
    setEditing(true);
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (pending || !repeat) return;
    setError(null);
    const label = repeat.options.find((o) => o.value === rule)?.label ?? "";
    save(
      { recurrence: rule, recurrence_until: rule === "none" ? "" : until },
      rule === "none" ? "La tâche ne se répète plus." : `Répétition : ${label.toLowerCase()}${until ? `, jusqu'au ${dateLongue(until).toLowerCase()}` : ""}.`,
      close,
      setError,
    );
  };

  return (
    <Row term="Répéter">
      {!editing && (
        <>
          <p className={`m-0 pt-2.5 text-[15px] text-encre ${!series && repeat ? "max-sm:hidden!" : ""}`} data-testid="todo-repeat-current">
            {series ? (
              <>
                <span aria-hidden="true">↻ </span>
                {todo.recurrence?.label ?? "Tâche récurrente"}
                {repeat?.until ? `, jusqu'au ${dateLongue(repeat.until).toLowerCase()}` : ""}
              </>
            ) : (
              "Ne se répète pas"
            )}
          </p>
          {series && <p className="m-0 text-sm text-texte-discret">Une série ne se coche pas : ce sont ses occurrences qui se cochent.</p>}
        </>
      )}
      {repeat &&
        (editing ? (
          <form onSubmit={submit} className="flex flex-wrap items-end gap-2" noValidate>
            <div className="flex flex-col gap-1">
              <label htmlFor={ids.rule} className={label}>
                Répéter
              </label>
              <select
                ref={select}
                id={ids.rule}
                value={rule}
                onChange={(e) => setRule(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Escape") {
                    e.preventDefault();
                    close();
                  }
                }}
                className={`${field} w-auto`}
              >
                {repeat.options.map((o) => (
                  <option key={o.value} value={o.value}>
                    {o.label}
                  </option>
                ))}
              </select>
            </div>
            {rule !== "none" && (
              <div className="flex flex-col gap-1">
                <label htmlFor={ids.until} className={label}>
                  Jusqu'au (facultatif)
                </label>
                <input
                  id={ids.until}
                  type="date"
                  value={until}
                  onChange={(e) => setUntil(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === "Escape") {
                      e.preventDefault();
                      close();
                    }
                  }}
                  className={`${field} w-auto`}
                />
              </div>
            )}
            <button type="submit" aria-disabled={pending || undefined} className={primary}>
              {pending ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={close} className={secondary}>
              Annuler
            </button>
            {error && (
              <p key={alertKey} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
                {error}
              </p>
            )}
          </form>
        ) : (
          <button ref={trigger} type="button" onClick={open} className={`${quiet} print:hidden`}>
            {series ? (
              <>
                Modifier <span className="sr-only">la répétition</span>
              </>
            ) : (
              "Répéter cette tâche"
            )}
          </button>
        ))}
    </Row>
  );
}

function Notes({ ctx }: { ctx: Ctx }) {
  const focusLater = useFocusAfterRender();
  const { todo } = ctx.data;
  const [editing, setEditing] = useState(false);
  const [error, setError, alertKey] = useAlertText();
  const editor = useRef<EditeurHandle>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  const { save, pending } = useSave(ctx);
  useEffect(() => {
    if (editing) editor.current?.focus();
  }, [editing]);
  const close = () => {
    setEditing(false);
    setError(null);
    focusLater(() => trigger.current ?? ctx.heading.current);
  };

  return (
    <Row term="Notes">
      {editing ? (
        <div className="flex w-full flex-col gap-2">
          <span id="todo-notes-label" className="sr-only">
            Notes de la tâche
          </span>
          <div className="w-full">
            <EditeurDocument
              ref={editor}
              id="todo-notes"
              label="Notes de la tâche"
              labelledBy="todo-notes-label"
              placeholder="Ajouter des détails…"
              initial={todo.notes_source_html ?? todo.notes_html ?? ""}
              televerser={(f) => envoyerFichier(f, { hubId: ctx.hubId })}
              describedBy={error ? "todo-notes-error" : undefined}
              onEchap={() => {
                close();
                return true;
              }}
            />
          </div>
          {error && (
            <p id="todo-notes-error" key={alertKey} role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <div className="flex flex-wrap gap-2">
            <button
              type="button"
              aria-disabled={pending || undefined}
              onClick={() => {
                if (pending) return;
                if (editor.current?.enCours()) return setError("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
                const html = editor.current?.html() ?? "";
                save({ notes: corpsVide(html) ? "" : html }, "Notes enregistrées.", close, setError);
              }}
              className={primary}
            >
              {pending ? "Enregistrement…" : "Enregistrer"}
            </button>
            <button type="button" onClick={close} className={secondary}>
              Annuler
            </button>
          </div>
        </div>
      ) : (
        <>
          {todo.notes_html ? (
            <div className={`${richText} w-full`} dangerouslySetInnerHTML={{ __html: todo.notes_html }} />
          ) : (
            <p className={`m-0 pt-2.5 text-[15px] text-texte-discret ${ctx.writable ? "max-sm:hidden!" : ""}`}>Aucune note.</p>
          )}
          {ctx.writable &&
            (todo.notes_editable ? (
              <button ref={trigger} type="button" onClick={() => setEditing(true)} className={`${quiet} print:hidden`}>
                {todo.notes_html ? "Modifier les notes" : "Ajouter des notes"}
              </button>
            ) : (
              <p className="m-0 text-sm text-texte-discret">
                Ces notes portent un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elles restent telles quelles.
              </p>
            ))}
        </>
      )}
    </Row>
  );
}

function Subtasks({ ctx }: { ctx: Ctx }) {
  const focusLater = useFocusAfterRender();
  const { data } = ctx;
  const projectId = seauDe(data);
  const add = useAddSubtask(projectId, data.todo.id);
  const trash = useTrashSubtask(projectId, data.todo.id);
  const update = useUpdateTodo(projectId, data.todo.id);
  const [title, setTitle] = useState("");
  const [error, setError, alertKey] = useAlertText();
  const [failed, setFailed] = useState<number | null>(null);
  const heading = useRef<HTMLHeadingElement>(null);
  const input = useRef<HTMLInputElement>(null);
  const done = data.subtasks.filter((s) => s.completed).length;
  const busy = add.isPending || trash.isPending || update.isPending;

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!title.trim()) return setError("Écris le titre de la sous-tâche.");
    setError(null);
    add.mutate(
      { hubId: ctx.hubId, title: title.trim() },
      {
        onSuccess: () => {
          ctx.announce(`Sous-tâche « ${title.trim()} » ajoutée.`);
          setTitle("");
          input.current?.focus();
        },
        onError: (x) => setError(failure(x, "La sous-tâche n'a pas pu être ajoutée. Ton texte est gardé.")),
      },
    );
  };
  const remove = (s: TodoSubtask) => {
    if (busy) return;
    setFailed(null);
    trash.mutate(
      { hubId: ctx.hubId, id: s.id },
      {
        onSuccess: () => {
          ctx.announce(`Sous-tâche « ${s.title} » mise à la corbeille.`);
          focusLater(() => input.current ?? heading.current);
        },
        onError: () => setFailed(s.id),
      },
    );
  };

  if (data.subtasks.length === 0 && !ctx.writable) return null;
  return (
    <section aria-labelledby="t-subtasks" className="mt-6 flex flex-col gap-2">
      <h2 ref={heading} id="t-subtasks" tabIndex={-1} className="m-0 text-base font-bold text-encre focus:outline-none">
        Sous-tâches
        {data.subtasks.length > 0 && (
          <span className="ml-2 rounded-full bg-tuile-lavande px-2 text-sm font-bold text-encre-douce">
            {done}/{data.subtasks.length} <span className="sr-only">accomplies</span>
          </span>
        )}
      </h2>
      {data.subtasks.length > 0 && (
        <ul className="m-0 flex list-none flex-col p-0">
          {data.subtasks.map((s) => (
            <SubtaskLine
              key={s.id}
              s={s}
              projectId={projectId}
              writable={ctx.writable}
              busy={busy}
              failed={failed === s.id}
              onToggle={(next, onDone, onError) => {
                setFailed(null);
                update.mutate(
                  { hubId: ctx.hubId, id: s.id, fields: { completed: next } },
                  {
                    onSuccess: () => {
                      onDone();
                      ctx.announce(`« ${s.title} » ${next ? "accomplie" : "rouverte"}.`);
                    },
                    onError: () => {
                      setFailed(s.id);
                      onError();
                    },
                  },
                );
              }}
              onRemove={() => remove(s)}
            />
          ))}
        </ul>
      )}
      {ctx.writable && (
        <form onSubmit={submit} className="flex flex-wrap items-end gap-2" noValidate>
          <label className="flex min-w-0 flex-1 basis-56 flex-col gap-1">
            <span className={label}>Nouvelle sous-tâche</span>
            <input
              ref={input}
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              readOnly={add.isPending}
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? "subtask-add-error" : undefined}
              className={field}
            />
          </label>
          <button type="submit" aria-disabled={add.isPending || undefined} className={primary}>
            Ajouter
          </button>
          {error && (
            <p id="subtask-add-error" key={alertKey} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
              {error}
            </p>
          )}
        </form>
      )}
    </section>
  );
}

function SubtaskLine({
  s,
  projectId,
  writable,
  busy,
  failed,
  onToggle,
  onRemove,
}: {
  s: TodoSubtask;
  projectId: Seau;
  writable: boolean;
  busy: boolean;
  failed: boolean;
  onToggle: (next: boolean, onDone: () => void, onError: () => void) => void;
  onRemove: () => void;
}) {
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, false);
  const done = s.completed || completing;
  const tick = () => {
    if (busy || completing) return;
    if (s.completed) {
      onToggle(false, cancel, cancel);
      return;
    }
    begin(() => onToggle(true, cancel, cancel));
  };
  return (
    <li className={`flex flex-wrap items-center gap-x-1 ${flourish.row}`}>
      {writable ? (
        <button
          type="button"
          role="checkbox"
          aria-checked={done}
          aria-label={s.title}
          aria-disabled={busy || completing || undefined}
          aria-describedby={failed ? `subtask-error-${s.id}` : undefined}
          onClick={tick}
          className={`-ml-3 flex h-11 w-11 flex-none items-center justify-center rounded-lg aria-disabled:cursor-wait ${focus}`}
        >
          <SubtaskBox done={done} className={flourish.box} />
        </button>
      ) : (
        <span role="img" aria-label={s.completed ? "Accomplie" : "À faire"} className="-ml-3 flex h-11 w-11 flex-none items-center justify-center">
          <SubtaskBox done={s.completed} />
        </span>
      )}
      <Link
        to={`${pagesDuSeau(projectId)}/todos/${s.id}`}
        className={`inline-flex min-h-11 min-w-0 flex-1 items-center [overflow-wrap:anywhere] no-underline hover:underline ${done ? "text-texte-discret" : "text-encre"} ${focus} ${flourish.title}`}
      >
        {s.title}
      </Link>
      {(s.due_on || s.assignees.length > 0) && (
        <span className="text-sm text-texte-discret">{[s.due_on && dateLongue(s.due_on), s.assignees.length > 0 && names(s.assignees)].filter(Boolean).join(" · ")}</span>
      )}
      {writable && (
        <button type="button" aria-disabled={busy || undefined} onClick={onRemove} className={`${quiet} text-texte-discret`}>
          Retirer <span className="sr-only">« {s.title} »</span>
        </button>
      )}
      {failed && (
        <p id={`subtask-error-${s.id}`} role="alert" className="m-0 basis-full text-sm font-bold text-alerte">
          Ça n'a pas marché. Réessaie.
        </p>
      )}
    </li>
  );
}

function SubtaskBox({ done, className = "" }: { done: boolean; className?: string }) {
  return (
    <span
      aria-hidden="true"
      className={`flex h-5 w-5 items-center justify-center rounded-full border-2 text-xs font-black ${done ? "border-ton-succes/40 bg-ton-succes text-white" : "border-filet-champ"} ${className}`}
    >
      {done ? "✓" : ""}
    </span>
  );
}

const notified = (n: number) =>
  n === 0
    ? "Personne ne sera prévenu quand quelqu'un commentera."
    : `${n} personne${n > 1 ? "s seront prévenues" : " sera prévenue"} quand quelqu'un commentera.`;

function Subscribers({ ctx }: { ctx: Ctx }) {
  const { data } = ctx;
  const follow = useFollowTodo(seauDe(data), data.todo.id);
  const [error, setError, alertKey] = useAlertText();
  return (
    <div className="mt-6 flex flex-col gap-2 border-t border-encre/10 pt-4">
      <div className="flex flex-wrap items-center gap-3">
        {ctx.writable && (
          <button
            type="button"
            aria-pressed={data.subscribed}
            aria-disabled={follow.isPending || undefined}
            onClick={() => {
              if (follow.isPending) return;
              setError(null);
              const want = !data.subscribed;
              follow.mutate(
                { hubId: ctx.hubId, follow: want },
                {
                  onSuccess: () => ctx.announce(want ? "Tu suis cette tâche." : "Tu ne suis plus cette tâche."),
                  onError: (x) => setError(failure(x, "Le changement n'a pas pu être enregistré.")),
                },
              );
            }}
            className={`${button} gap-2 ${data.subscribed ? "bg-vert-action text-white" : "bg-white text-encre ring-1 ring-inset ring-prune/40"} aria-disabled:opacity-60`}
          >
            {data.subscribed && <span aria-hidden="true">✓</span>}
            Suivre cette tâche
          </button>
        )}
        <p className="m-0 text-sm text-encre-douce">{notified(data.subscribers.length)}</p>
      </div>
      {data.subscribers.length > 0 && (
        <details className="text-sm">
          <summary className={`inline-flex min-h-11 cursor-pointer items-center text-prune underline ${focus}`}>Voir les abonnés</summary>
          <p className="m-0 text-encre-douce [overflow-wrap:anywhere]">{names(data.subscribers)}</p>
        </details>
      )}
      {error && (
        <p key={alertKey} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

// Move, copy, nest, up next, archive, trash: v1's « ··· » of the to-do page,
// folded behind a page-level ··· at the top right (same pattern as GestesDeLOutil).
const menuItem = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focus}`;

function Gestures({ ctx }: { ctx: Ctx }) {
  const focusLater = useFocusAfterRender();
  const { data } = ctx;
  const navigate = useNavigate();
  const [menuOpen, setMenuOpen] = useState(false);
  const [open, setOpen] = useState<"move" | "copy" | "nest" | "trash" | null>(null);
  const [error, setError, alertKey] = useAlertText();
  const errorId = useId();
  const idMenu = useId();
  const trigger = useRef<HTMLButtonElement>(null);
  const menu = useRef<HTMLDivElement>(null);
  const trash = useTrashTodo(seauDe(data));
  const archive = useArchiveTodo(seauDe(data), data.todo.id);
  const upNext = useUpNextTodo(seauDe(data), data.todo.id);
  const archived = data.todo.status === "archived";
  const hasHosts = data.todo.nest_hosts.length > 0;

  useEffect(() => {
    if (!menuOpen) return;
    const outside = (e: MouseEvent) => {
      const t = e.target as Node;
      if (!menu.current?.contains(t) && !trigger.current?.contains(t)) setMenuOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [menuOpen]);

  useEffect(() => {
    if (!menuOpen) return;
    menu.current?.querySelector<HTMLElement>('[role="menuitem"]')?.focus();
  }, [menuOpen]);

  const closeMenu = () => {
    setMenuOpen(false);
    trigger.current?.focus();
  };

  const items = () => [...(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const onMenuKey = (e: KeyboardEvent<HTMLDivElement>) => {
    const list = items();
    const i = list.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      list[(j + list.length) % list.length]?.focus();
    };
    if (e.key === "ArrowDown") go(i + 1);
    else if (e.key === "ArrowUp") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(list.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      closeMenu();
    }
  };

  const closePanel = () => {
    setOpen(null);
    setError(null);
    focusLater(() => trigger.current ?? ctx.heading.current);
  };

  const pickPanel = (which: "move" | "copy" | "nest" | "trash") => {
    setError(null);
    setMenuOpen(false);
    setOpen(which);
  };

  const toggleArchive = () => {
    if (archive.isPending) return;
    setMenuOpen(false);
    setError(null);
    const archiver = !archived;
    archive.mutate(
      { hubId: ctx.hubId, archiver },
      {
        onSuccess: () => {
          ctx.announce(archiver ? `« ${data.todo.title} » est archivée.` : `« ${data.todo.title} » est restaurée.`);
          focusLater(() => trigger.current ?? ctx.heading.current);
        },
        onError: (x) => {
          setError(failure(x, archiver ? "La tâche n'a pas pu être archivée." : "La tâche n'a pas pu être restaurée."));
          focusLater(() => trigger.current ?? ctx.heading.current);
        },
      },
    );
  };

  const toggleUpNext = () => {
    if (upNext.isPending || !data.todo.up_next) return;
    setMenuOpen(false);
    setError(null);
    const dedans = !data.todo.up_next.on;
    upNext.mutate(
      { hubId: ctx.hubId, dedans },
      {
        onSuccess: () => {
          ctx.announce(dedans ? "Tâche mise dans les tâches prioritaires." : "Tâche retirée des tâches prioritaires.");
          focusLater(() => trigger.current ?? ctx.heading.current);
        },
        onError: (x) => {
          setError(failure(x, dedans ? "La tâche n'a pas pu être mise dans les tâches prioritaires." : "La tâche n'a pas pu être retirée des tâches prioritaires."));
          focusLater(() => trigger.current ?? ctx.heading.current);
        },
      },
    );
  };

  return (
    <section aria-label="Gestes sur la tâche" className="flex flex-col gap-3 print:hidden">
      <div className="relative flex justify-end">
        <button
          ref={trigger}
          type="button"
          aria-haspopup="menu"
          aria-expanded={menuOpen}
          aria-controls={menuOpen ? idMenu : undefined}
          aria-label="Plus d'actions"
          title="Plus d'actions"
          aria-describedby={error ? errorId : undefined}
          onClick={() => {
            setError(null);
            setMenuOpen((o) => !o);
          }}
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focus}`}
        >
          <span aria-hidden="true">···</span>
        </button>
        {menuOpen && (
          <div
            ref={menu}
            id={idMenu}
            role="menu"
            aria-label="Plus d'actions"
            onKeyDown={onMenuKey}
            className="absolute right-0 top-full z-20 mt-1 w-72 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
          >
            <button type="button" role="menuitem" onClick={() => pickPanel("move")} className={menuItem}>
              Déplacer
            </button>
            <button type="button" role="menuitem" onClick={() => pickPanel("copy")} className={menuItem}>
              Copier
            </button>
            {hasHosts && (
              <button type="button" role="menuitem" onClick={() => pickPanel("nest")} className={menuItem}>
                Ranger sous une tâche…
              </button>
            )}
            {data.todo.up_next && (
              <button type="button" role="menuitem" aria-disabled={upNext.isPending || undefined} onClick={toggleUpNext} className={menuItem}>
                {data.todo.up_next.on ? "Retirer des tâches prioritaires" : "Mettre dans les tâches prioritaires"}
              </button>
            )}
            <button type="button" role="menuitem" aria-disabled={archive.isPending || undefined} onClick={toggleArchive} className={menuItem}>
              {archived ? "Restaurer" : "Archiver"}
            </button>
            {/* La section « Tâches » du collectif n'a pas encore de corbeille où la récupérer : on archive. */}
            {!data.project.collectif && (
              <button type="button" role="menuitem" onClick={() => pickPanel("trash")} className={menuItem}>
                Mettre à la corbeille
              </button>
            )}
          </div>
        )}
      </div>
      {(open === "move" || open === "copy") && <Destination ctx={ctx} mode={open} onClose={closePanel} />}
      {open === "nest" && (
        <Ranger
          ctx={ctx}
          onClose={closePanel}
          onDone={() => {
            setOpen(null);
            setError(null);
            focusLater(() => ctx.heading.current);
          }}
        />
      )}
      {open === "trash" && (
        <ConfirmationEnLigne
          texte={`Mettre « ${data.todo.title} » à la corbeille ? Ses sous-tâches et commentaires partent avec elle ; elle se récupère depuis la corbeille du projet.`}
          libelle="Mettre à la corbeille"
          danger
          envoi={trash.isPending}
          onAnnuler={closePanel}
          onConfirmer={() =>
            trash.mutate(
              { hubId: ctx.hubId, id: data.todo.id },
              {
                onSuccess: () => navigate(ctx.depuisAcademy ? TACHES_ACADEMY : ecranDesTaches(seauDe(data)), { state: { annonce: `« ${data.todo.title} » est à la corbeille.` } }),
                onError: (x) => setError(failure(x, "La tâche n'a pas pu être mise à la corbeille.")),
              },
            )
          }
        />
      )}
      {error && (
        <p id={errorId} key={alertKey} role="alert" className="m-0 text-right text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </section>
  );
}

// « Ranger sous une tâche… » (v1 `_todo_line_menu`): the to-do becomes a subtask of a sibling chosen in a
// searchable list. POST /todos/:id/nest; the server refuses what the model refuses (422 nest_refused).
function Ranger({ ctx, onClose, onDone }: { ctx: Ctx; onClose: () => void; onDone: () => void }) {
  const { data } = ctx;
  const id = useId();
  const champ = `${id}-hote`;
  const nest = useNestTodo(seauDe(data), data.todo.id);
  const [host, setHost] = useState("");
  const [error, setError, alertKey] = useAlertText();
  useEffect(() => {
    document.getElementById(champ)?.focus();
  }, [champ]);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (nest.isPending) return;
    if (!host) {
      setError("Choisis une tâche.");
      document.getElementById(champ)?.focus();
      return;
    }
    setError(null);
    const title = data.todo.nest_hosts.find((h) => String(h.id) === host)?.title ?? "";
    nest.mutate(
      { hubId: ctx.hubId, hostId: Number(host) },
      {
        onSuccess: () => {
          ctx.announce(`« ${data.todo.title} » est rangée sous « ${title} ».`);
          onDone();
        },
        onError: (x) => {
          setError(failure(x, "La tâche n'a pas pu être rangée."));
          document.getElementById(champ)?.focus();
        },
      },
    );
  };

  return (
    <form onSubmit={submit} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4" noValidate data-testid="todo-nest-form">
      <p id={`${id}-aide`} className="m-0 text-sm text-encre-douce">
        Elle deviendra une sous-tâche de la tâche choisie, dans la même liste.
      </p>
      <ListeCherchable
        etiquette="Ranger sous"
        etiquetteVisible={label}
        options={[{ valeur: "", libelle: "Choisis une tâche" }, ...data.todo.nest_hosts.map((h) => ({ valeur: String(h.id), libelle: h.title }))]}
        valeur={host}
        onChoisir={(v) => {
          setHost(v);
          setError(null);
        }}
        inputId={champ}
        invalid={error ? true : undefined}
        describedBy={error ? `${id}-erreur` : `${id}-aide`}
        className="sm:max-w-md"
        testId="todo-nest-hote"
      />
      {error && (
        <p id={`${id}-erreur`} key={alertKey} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="submit" aria-disabled={nest.isPending || undefined} className={primary}>
          Ranger
        </button>
        <button type="button" onClick={onClose} className={secondary}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Destination({ ctx, mode, onClose }: { ctx: Ctx; mode: "move" | "copy"; onClose: () => void }) {
  const { data } = ctx;
  const id = useId();
  const query = useTodoDestinations(seauDe(data), data.todo.id, true);
  const move = useMoveTodo(seauDe(data), data.todo.id);
  const copy = useCopyTodo(seauDe(data), data.todo.id);
  const navigate = useNavigate();
  const [target, setTarget] = useState("");
  const [withComments, setWithComments] = useState(false);
  const [error, setError, alertKey] = useAlertText();
  const select = useRef<HTMLSelectElement>(null);
  const groups = query.data?.[mode] ?? [];
  const pending = move.isPending || copy.isPending;
  useEffect(() => {
    if (query.data) select.current?.focus();
  }, [query.data]);

  const labelOf = (value: string) => {
    for (const g of groups) for (const e of g.entries) if (String(e.id) === value) return `${e.label} (${g.project.name})`;
    return "";
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (pending) return;
    if (!target) return setError("Choisis une liste.");
    setError(null);
    const where = labelOf(target);
    const groupe = groups.find((g) => g.entries.some((e) => String(e.id) === target));
    // La section « Tâches » du collectif est un seau à part, comme un autre projet.
    const elsewhere: Seau | undefined = groupe && (groupe.project.collectif ? COLLECTIF : groupe.project.id);
    const options = {
      onSuccess: () => {
        const said = mode === "move" ? `Tâche déplacée dans ${where}.` : `Tâche copiée dans ${where}.`;
        // Moved to another project: the page follows the to-do there.
        if (mode === "move" && elsewhere && elsewhere !== seauDe(data)) {
          navigate(`${pagesDuSeau(elsewhere)}/todos/${data.todo.id}`, { replace: true, state: { annonce: said } });
          return;
        }
        ctx.announce(said);
        onClose();
      },
      onError: (x: unknown) => setError(failure(x, mode === "move" ? "La tâche n'a pas pu être déplacée." : "La tâche n'a pas pu être copiée.")),
    };
    if (mode === "move") move.mutate({ hubId: ctx.hubId, destinationId: Number(target) }, options);
    else copy.mutate({ hubId: ctx.hubId, destinationId: Number(target), withComments }, options);
  };

  return (
    <form onSubmit={submit} className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-white p-4" noValidate>
      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des listes…
        </p>
      ) : query.isError ? (
        <p role="alert" className="m-0 font-bold text-alerte">
          Les listes n'ont pas pu être chargées.
        </p>
      ) : groups.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucune autre liste où {mode === "move" ? "la déplacer" : "la copier"}.</p>
      ) : (
        <>
          <label htmlFor={`${id}-target`} className={label}>
            {mode === "move" ? "Déplacer vers" : "Copier dans"}
          </label>
          <select
            ref={select}
            id={`${id}-target`}
            value={target}
            onChange={(e) => setTarget(e.target.value)}
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? `${id}-error` : undefined}
            className={`${field} sm:max-w-md`}
          >
            <option value="">Choisis une liste</option>
            {groups.map((g) => (
              <optgroup key={`${g.project.collectif ? "c" : "p"}-${g.project.id}`} label={g.project.name}>
                {g.entries.map((e) => (
                  <option key={e.id} value={e.id}>
                    {e.label}
                  </option>
                ))}
              </optgroup>
            ))}
          </select>
          {mode === "copy" && (
            <label className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
              <input type="checkbox" checked={withComments} onChange={(e) => setWithComments(e.target.checked)} className="h-4 w-4 accent-prune" />
              Copier aussi les commentaires
            </label>
          )}
        </>
      )}
      {error && (
        <p id={`${id}-error`} key={alertKey} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        {groups.length > 0 && (
          <button type="submit" aria-disabled={pending || undefined} className={primary}>
            {mode === "move" ? "Déplacer" : "Copier"}
          </button>
        )}
        <button type="button" onClick={onClose} className={secondary}>
          Annuler
        </button>
      </div>
    </form>
  );
}

function Comments({ ctx }: { ctx: Ctx }) {
  const { data } = ctx;
  const comment = useCommentTodo(seauDe(data), data.todo.id);
  const editor = useRef<EditeurHandle>(null);
  const list = useRef<HTMLOListElement>(null);
  useAtteindreLeCommentaire(data.comments);
  const [error, setError, alertKey] = useAlertText();
  const [focusLast, setFocusLast] = useState(false);
  const heading = useRef<HTMLHeadingElement>(null);
  // La note vocale du commentaire (v1 `shared/_voice_recorder`) : envoyée dès l'arrêt, elle part avec le texte, ou seule.
  const note = useNoteVocale(ctx.hubId, ctx.announce, "commentaire");

  // The comment just posted, once the page has reloaded: focus goes to it.
  useEffect(() => {
    if (!focusLast) return;
    list.current?.querySelector<HTMLElement>("li:last-child")?.focus();
    setFocusLast(false);
  }, [focusLast, data.comments.length]);

  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (comment.isPending) return;
    const attente = noteEnAttente(note);
    if (attente) {
      setError(attente);
      return;
    }
    const html = editor.current?.html() ?? "";
    if (!texteDe(html) && !note.signedId) {
      setError("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
      editor.current?.focus();
      return;
    }
    setError(null);
    comment.mutate(
      { hubId: ctx.hubId, html: texteDe(html) ? html : "", noteVocale: note.signedId },
      {
        onSuccess: () => {
          editor.current?.vider();
          note.vider();
          ctx.announce("Commentaire publié.");
          setFocusLast(true);
        },
        onError: (x) => setError(failure(x, "Le commentaire n'a pas pu être publié. Ton texte est gardé.")),
      },
    );
  };

  return (
    <>
    <References references={data.references} />
    <section aria-labelledby="t-comments" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 ref={heading} id="t-comments" tabIndex={-1} className="m-0 text-lg font-bold text-encre outline-none">
          Commentaires
        </h2>
      </div>
      {data.comments.length === 0 ? (
        <p className="m-0 text-texte-discret">Aucun commentaire.</p>
      ) : (
        <ol ref={list} className="m-0 flex list-none flex-col gap-3 p-0">
          {data.comments.map((c) => (
            <CommentCard
              key={c.id}
              c={c}
              author={c.author?.name ?? "Quelqu'un"}
              meta={<time dateTime={c.created_at}>{dateAndTime(c.created_at)}</time>}
              body={c.body_html && <div className={richText} dangerouslySetInnerHTML={{ __html: c.body_html }} />}
              extra={c.voice_note && <LecteurNoteVocale note={c.voice_note} />}
              hubId={ctx.hubId}
              queryKey={projectTodoKey(seauDe(data), data.todo.id)}
              announce={ctx.announce}
              onTrashed={() => heading.current?.focus()}
            />
          ))}
        </ol>
      )}
      {ctx.writable && (
        <form onSubmit={submit} className="flex flex-col gap-2" noValidate>
          <span id="todo-comment-label" className="text-sm font-bold text-encre">
            Ajouter un commentaire
          </span>
          <EditeurDocument
            ref={editor}
            id="todo-comment"
            label="Ajouter un commentaire"
            labelledBy="todo-comment-label"
            describedBy={error ? "todo-comment-error" : undefined}
            initial=""
          />
          {error && (
            <p id="todo-comment-error" key={alertKey} role="alert" className="m-0 text-sm font-bold text-alerte">
              {error}
            </p>
          )}
          <NoteDuComposer note={note} />
          <div className="flex flex-wrap items-center gap-2">
            <button type="submit" aria-disabled={comment.isPending || undefined} className={primary}>
              {comment.isPending ? "Publication…" : "Commenter"}
            </button>
            {note.possible && note.etat === "repos" && (
              <button ref={note.refs.micro} type="button" onClick={() => void note.demarrer()} className={`${button} gap-2 bg-white text-encre ring-1 ring-inset ring-encre/14`}>
                <span aria-hidden="true">🎙</span>
                Enregistrer une note vocale
              </button>
            )}
          </div>
        </form>
      )}
    </section>
    </>
  );
}
