import { createContext, useContext, useEffect, useId, useRef, useState, type FormEvent, type KeyboardEvent, type ReactNode, type RefObject } from "react";
import { useKeepInViewport } from "../../ui/useKeepInViewport";
import { ProjectTabs } from "./ProjectTabs";
import { Link, useLocation, useParams, useSearchParams } from "react-router";
import { Breadcrumb } from "../../ui/Navigation";
import { PageHeader } from "../../ui/PageHeader";
import { ApiError } from "../../api/client";
import {
  useAddTask,
  useCheckTask,
  useToolSubscription,
  useRetainFinishedLists,
  useProjectTasks,
  type Container,
  type AdditionPosition,
  type TaskList,
  type ProjectTask,
  type ProjectTasks,
  type TodosetProject,
} from "../../api/projectTodoset";
import { moveInOrder, useOrderGroups, useOrderLists } from "../../api/projectTodoset";
import { useCreateTodolist } from "../../api/projectTodolist";
import { useNavigate } from "react-router";
import { gapInDays, dueDate, dayAndMonth } from "../../lib/dates";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { openRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { type EditorHandle } from "../messaging/RichEditor";
import type { Origin } from "./fromAcademy";
import { COLLECTIVE, isCollective, bucketPages, routeBucket } from "./taskBucket";
import { Body, field as fieldClass } from "./editing";
import { GroupedBar } from "./TasksGroupActions";
import { useFocusAfter } from "./cards";
import { copyText } from "./ItemActions";
import { AddGroup, MoveLists } from "./TasksOrganisation";
import { Fingerprint, DragAndDrop, useDrag } from "./TasksDrag";
import { ContextualMenu, contextualMenuItem as contextualMenuItemClass } from "./ContextualMenu";
import { useArchiveTodo, useMoveTodo, useTodoDestinations, useTrashTodo, useUpdateTodo } from "../../api/projectTodo";
import { useUpdateTodolist } from "../../api/projectTodolist";
import { SearchableList } from "../../ui/SearchableList";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { AssignTask, TransformInGroup, usePromote } from "./TasksGroups";
import { useArchiveGroup, useRenameGroup, type TaskGroup } from "../../api/projectTodoset";
import { EmptyState } from "../../ui/Feedback";

// L'onglet « Tâches » d'un projet v2 : son todoset, comme l'écran v1
// (todosets/show) : les tâches libres en tête, puis les listes dans l'ordre v1,
// leurs groupes, les accomplies repliées au pied de chaque liste, les listes
// entièrement terminées repliées sous les autres.
// « Filtrer les tâches » (?q=, fait au serveur ; pas dans la section du collectif), gestes d'outil derrière ··· (« Me notifier… », « Copier le lien »)
// et gestes groupés (cocher : assigner, échéance, décaler, déplacer, archiver, corbeille) sont portés (racines d'outil, 2/3).
// Gestes portés : cocher, décocher, ajouter une tâche (titre seul) en fin de
// liste, de groupe ou en tâche libre, créer une liste ; chaque liste a sa page
// (TodolistPage). Les modèles ont leur page ; déplacer ou copier une liste est sur sa page ; les groupes, l'ordre des listes et le déplacement de l'outil sont ici (onglet du projet).

const buttonClass =
  "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune md:min-h-9";
const focusable = "focus-visible:outline-2 focus-visible:outline-prune";
// Un titre qui reçoit le focus par le code le montre, clavier ou pas.
const focusTitleClass = "rounded focus:outline-2 focus:outline-offset-2 focus:outline-prune";

// Ce qui touche à l'écran entier, partagé par les lignes et les champs d'ajout.
type Screen = {
  date: string;
  hubId: number;
  singleReading: boolean;
  todosetId: number;
  projectId: string;
  announce: (message: string) => void;
  busy: boolean;
  inProgress: { id: number; done: boolean } | null;
  failure: number | null;
  toggle: (t: ProjectTask, neighbours: ProjectTask[], fallbacks: string[], focusAtClick?: Element | null) => void;
  // Le niveau du titre d'une liste ; ses groupes sont un cran plus bas.
  level: 2 | 3;
  // La liste unique d'une activité : ses listes sont des groupes, montrés en cartes.
  grouped: boolean;
  // Le chemin d'une tâche : la page React sous l'onglet du projet, la v1 ailleurs.
  toTask: (id: number) => string;
  // Le chemin de la page d'une liste (avec `?from=academy` quand l'outil est monté sous Academy › Tâches).
  toList: (id: number) => string;
  inReact: boolean;
  moveTool: boolean;
  // La section « Tâches » du collectif (hors projet) : ni modèles, ni déplacement de l'outil, ni « Déplacer vers Tâches ».
  collective: boolean;
  // Une liste d'un projet peut rejoindre la section « Tâches » (le geste vit sur la page de la liste).
  migratable: boolean;
  // Les tâches cochées pour un geste groupé (v1 #791) ; null quand l'écran n'en offre pas (lecture seule, page d'une liste, lentille Academy).
  selection: number[] | null;
  toggleSelection: (id: number) => void;
  // Les personnes à qui assigner une tâche depuis sa ligne (vide en lecture seule).
  people: { id: number; name: string }[];
  // Les listes de l'outil (pour « Transformer en groupe d'une autre liste »).
  otherLists: { id: number; title: string }[];
};
const ScreenCtx = createContext<Screen | null>(null);
export const useScreen = () => useContext(ScreenCtx)!;

// « 2026-11-28 » → « 28/11 », la date d'une accomplie en v1.
const jjmm = (iso: string) => `${iso.slice(8, 10)}/${iso.slice(5, 7)}`;

// Les tâches cochables d'un bloc, de la plus proche à la plus lointaine
// (la suivante d'abord à distance égale) ; une série récurrente est sautée.
function near(neighbours: ProjectTask[], id: number): ProjectTask[] {
  const i = neighbours.findIndex((v) => v.id === id);
  const order: ProjectTask[] = [];
  for (let d = 1; d < neighbours.length; d++) {
    for (const v of [neighbours[i + d], neighbours[i - d]]) if (v && v.completable) order.push(v);
  }
  return order;
}

// Une tâche née en tête ou sous une autre : le focus rentre d'abord au déclencheur (le formulaire vient de
// partir), puis suit la nouvelle tâche dès que l'onglet rechargé la montre, sauf si l'on est allé ailleurs.
function followTask(id: number | undefined, trigger: RefObject<HTMLElement | null>) {
  if (!id) return;
  let attempts = 0;
  const attempt = () => {
    const el = document.getElementById(`case-${id}`);
    const active = document.activeElement;
    if (el) {
      if (!active || active === document.body || active === trigger.current) el.focus();
    } else if (++attempts < 20) window.setTimeout(attempt, 50);
  };
  window.setTimeout(attempt, 0);
}

// Une cible de focus doit être visible : pas dans un repli fermé (sauf son résumé).
function reachable(el: HTMLElement | null): el is HTMLElement {
  if (!el) return false;
  const fallback = el.closest("details");
  return !fallback || fallback.open || el.tagName === "SUMMARY";
}

export function Tasks() {
  // Sans `id` dans la route (/tasks) : la section « Tâches » du collectif, hors projet.
  const { id: routeId } = useParams();
  const id = routeBucket(routeId);
  const collective = isCollective(id);
  // Le « Filtrer… » vit dans l'adresse (?q=) : on le partage, on y revient ; la frappe attend 300 ms.
  const [params, setParams] = useSearchParams();
  // La section « Tâches » du collectif n'a pas de filtre : un ?q= resté dans l'adresse y est ignoré.
  const q = collective ? "" : (params.get("q") ?? "").trim();
  const [input, setInput] = useState(params.get("q") ?? "");
  useEffect(() => {
    if (collective) return;
    const t = window.setTimeout(() => {
      const wanted = input.trim();
      if (wanted === q) return;
      setParams(
        (p) => {
          const n = new URLSearchParams(p);
          if (wanted) n.set("q", wanted);
          else n.delete("q");
          return n;
        },
        { replace: true },
      );
    }, 300);
    return () => window.clearTimeout(t);
  }, [collective, input, q, setParams]);
  const query = useProjectTasks(id, q);
  const filterField = useRef<HTMLInputElement>(null);
  const title = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const notFound = query.error instanceof ApiError && query.error.status === 404;
  const booked = collective && query.error instanceof ApiError && query.error.status === 403;
  // Ce qu'a dit la page d'une tâche en y renvoyant (la tâche mise à la corbeille).
  const venue = useLocation();
  const [back, setBack] = useState("");
  useEffect(() => {
    const says = (venue.state as { announcement?: string } | null)?.announcement;
    if (!says) return;
    const t = window.setTimeout(() => setBack(says), 50);
    title.current?.focus();
    return () => window.clearTimeout(t);
  }, [venue.key, venue.state]);

  return (
    <div className={`flex flex-col gap-5 pb-10 ${collective ? "max-w-page" : "max-w-page"}`}>
      {collective ? <CollectiveHeader data={data} title={title} /> : <Header data={data} title={title} />}

      {query.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des tâches…
        </p>
      ) : booked ? (
        <p className="m-0 text-encre-douce">Les tâches du collectif sont réservées à ses membres actifs.</p>
      ) : notFound ? (
        <p className="m-0 text-encre-douce">
          Ce projet est introuvable, ou tu n'y as pas accès.{" "}
          <Link to="/projects" className={`font-bold text-prune underline ${focusable}`}>
            Voir mes projets
          </Link>
        </p>
      ) : query.isError || !data ? (
        <div role="alert" className="flex flex-wrap items-center gap-3">
          <p className="m-0">Impossible de charger les tâches.</p>
          <button
            type="button"
            onClick={() => {
              title.current?.focus();
              void query.refetch();
            }}
            className={`${buttonClass} bg-encre px-4 text-white hover:bg-encre-douce focus-visible:outline-offset-2`}
          >
            Réessayer
          </button>
        </div>
      ) : data.todoset === null ? (
        <p className="m-0 text-encre-douce">Ce projet n'a pas d'outil Tâches.</p>
      ) : (
        <>
          {!collective && (
            <div role="search" className="flex flex-wrap items-end gap-2">
              <label className="flex min-w-0 flex-1 flex-col gap-1 text-sm font-bold text-encre sm:max-w-sm">
                Filtrer les tâches
                <input
                  ref={filterField}
                  id="filtre-taches"
                  type="search"
                  value={input}
                  onChange={(e) => setInput(e.target.value)}
                  placeholder="Titre, liste ou notes"
                  className={fieldClass}
                />
              </label>
              {input && (
                <button
                  type="button"
                  onClick={() => {
                    setInput("");
                    filterField.current?.focus();
                  }}
                  className={`${buttonClass} border border-encre/20 bg-white text-encre`}
                >
                  Effacer le filtre
                </button>
              )}
            </div>
          )}
          <TaskTool data={data} projectId={id} title={title} taskPage />
        </>
      )}
      <div role="status" className="sr-only">
        {back}
      </div>
    </div>
  );
}

// L'outil Tâches d'un projet, avec ses gestes (cocher, ajouter) : l'onglet du
// projet le monte sous son en-tête, Academy › Tâches une fois par projet. Le
// focus retombe sur `titre` quand rien de plus proche ne reste.
// `niveau` : le niveau de titre des listes, 2 sous le titre de la page (onglet
// Tâches d'un projet), 3 quand l'outil est monté sous un titre de niveau 2
// (Academy › Tâches, un bloc par projet).
// `taskPage` : une tâche (et une liste) s'ouvre sur sa page React (onglet
// Tâches du projet) ; sans lui, sur la page v1.
// `listPage` : la page d'une liste, dont le titre est le H1 de la page ; seule
// sa liste est montrée, accomplies visibles comme en v1 (todolists/show).
export function TaskTool({
  data,
  projectId,
  title,
  level = 2,
  taskPage = false,
  listPage = false,
  moveTool = true,
  fromAcademy = null,
  grouped = false,
  body,
}: {
  data: ProjectTasks;
  projectId: string;
  title: RefObject<HTMLElement | null>;
  level?: 2 | 3;
  taskPage?: boolean;
  listPage?: boolean;
  // « Déplacer les listes » (tout l'outil vers un autre projet) : l'onglet Tâches d'un projet l'offre, l'écran
  // Tâches de l'Academy, qui empile les outils de plusieurs projets, non (la v1 ne l'y offrait pas).
  moveTool?: boolean;
  // Monté ailleurs que dans un projet (Academy › Tâches, l'activité) : les pages d'une liste et d'une tâche
  // portent `?from=…`, pour y revenir.
  fromAcademy?: Origin | null;
  // La liste unique d'une activité Academy (Michael, 2027-01-01) : les listes y sont des groupes, en cartes.
  grouped?: boolean;
  // A list shown its own way (the steps of a mini-project), with the same rows and gestures.
  body?: ReactNode;
}) {
  const check = useCheckTask(projectId);
  const [announcement, setAnnouncement] = useState("");
  const [failure, setFailure] = useState<number | null>(null);
  // Où rendre le focus une fois l'onglet rechargé : la première cible présente.
  const [targets, setTargets] = useState<string[] | null>(null);
  // L'élément qui avait le focus au clic : si on est allé ailleurs depuis (un
  // champ d'ajout, un lien), le rechargement ne le reprend pas.
  const departure = useRef<Element | null>(null);
  const beforeAction = useRef<ProjectTasks | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const todosetId = data.todoset!.id;
  // La sélection des gestes groupés : seulement sur l'onglet du projet, en écriture.
  const groups = taskPage && !listPage && !fromAcademy && !data.project.read_only;
  const [selection, setSelection] = useState<number[]>([]);
  // Une tâche qui a quitté l'écran (archivée, déplacée ailleurs, filtrée) n'est plus sélectionnée.
  useEffect(() => {
    const t = data.todoset!;
    const present = new Set<number>();
    const add = (l: ProjectTask[]) => l.forEach((x) => present.add(x.id));
    add(t.free.tasks);
    add(t.free.completed);
    for (const l of t.lists) {
      add(l.tasks);
      add(l.completed);
      l.groups.forEach((g) => add(g.tasks));
    }
    setSelection((s) => {
      const remainder = s.filter((i) => present.has(i));
      return remainder.length === s.length ? s : remainder;
    });
  }, [data]);
  const toggleSelection = (id: number) => setSelection((s) => (s.includes(id) ? s.filter((i) => i !== id) : [...s, id]));

  // Vider puis réécrire : un message identique au précédent est relu.
  const announce = (message: string) => {
    setAnnouncement("");
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setAnnouncement(message), 50);
  };
  useEffect(() => () => clearTimeout(timer.current), []);

  useEffect(() => {
    if (targets === null || check.isPending) return;
    // La matière vient du parent : après un geste réussi, on attend qu'elle
    // soit relue (une case cochée la change toujours) avant de chercher la cible.
    if (!check.isError && data === beforeAction.current) return;
    const active = document.activeElement;
    const free = active === departure.current || active === null || active === document.body || !active.isConnected;
    // L'appel a échoué : la ligne reste là, le focus aussi.
    if (!check.isError && free) {
      const el = [...targets, `listes-terminees-${todosetId}`].map((c) => document.getElementById(c)).find(reachable);
      (el ?? title.current)?.focus();
    }
    setTargets(null);
  }, [targets, check.isPending, check.isError, data]);

  const toggle = (t: ProjectTask, neighbours: ProjectTask[], fallbacks: string[], focusAtClick?: Element | null) => {
    if (check.isPending) return;
    const done = !t.completed;
    // Prefer the focus from the click (before the flourish delay); otherwise the
    // user may have moved elsewhere and we must not steal that caret back.
    departure.current = focusAtClick !== undefined ? focusAtClick : document.activeElement;
    beforeAction.current = data;
    // Cochée, la tâche rejoint les accomplies repliées : le focus passe à la
    // case cochable la plus proche du même bloc (suivante d'abord, en
    // s'éloignant), sinon à l'ajout du bloc, à son repli, puis à son titre.
    // Décochée, elle revient parmi les tâches à faire : le focus la suit.
    if (done) {
      setTargets([...near(neighbours, t.id).map((v) => `case-${v.id}`), ...fallbacks]);
    } else {
      setTargets([`case-${t.id}`, ...fallbacks]);
    }
    setFailure(null);
    check.mutate(
      { id: t.id, hubId: data.project.hub_id, done: done },
      {
        onSuccess: () => announce(done ? `« ${t.title} » est accomplie.` : `« ${t.title} » est de nouveau à faire.`),
        onError: () => {
          setFailure(t.id);
          announce(`Impossible de modifier « ${t.title} ». Réessaie.`);
        },
      },
    );
  };

  return (
    <ScreenCtx.Provider
      value={{
        date: data.date,
        hubId: data.project.hub_id,
        singleReading: data.project.read_only,
        todosetId,
        projectId: projectId,
        announce,
        busy: check.isPending,
        inProgress: check.isPending && check.variables ? { id: check.variables.id, done: check.variables.done } : null,
        failure: failure,
        toggle,
        level: level,
        grouped,
        toTask: (task: number) => (taskPage ? `${bucketPages(projectId)}/todos/${task}${fromAcademy?.query ?? ""}` : openRecording(task)),
        toList: (list: number) => `${bucketPages(projectId)}/todolists/${list}${fromAcademy?.query ?? ""}`,
        inReact: taskPage,
        moveTool: moveTool && !isCollective(projectId),
        collective: isCollective(projectId),
        migratable: taskPage && !isCollective(projectId) && !fromAcademy && !data.project.read_only,
        selection: groups ? selection : null,
        toggleSelection,
        people: data.project.read_only ? [] : (data.todoset!.people ?? []),
        otherLists: data.todoset!.lists.filter((l) => !l.finished).map((l) => ({ id: l.id, title: l.title })),
      }}
    >
      <p role="status" className="sr-only">
        {announcement}
      </p>
      <DragAndDrop data={data} projectId={projectId} active={taskPage && !data.project.read_only && !data.todoset!.filter} announce={announce}>
        {body ?? (listPage ? <SingleList list={data.todoset!.lists[0]!} /> : <Table data={data} onEmpty={() => setSelection([])} title={title} />)}
      </DragAndDrop>
    </ScreenCtx.Provider>
  );
}

// L'en-tête de la section « Tâches » du collectif : pas de projet, pas d'onglets.
function CollectiveHeader({ data, title }: { data: ProjectTasks | undefined; title: RefObject<HTMLHeadingElement | null> }) {
  const p = data?.project;
  const todoset = data?.todoset;
  const [announcement, setAnnouncement] = useState("");
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const announce = (message: string) => {
    setAnnouncement("");
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setAnnouncement(message), 50);
  };
  useEffect(() => () => clearTimeout(timer.current), []);
  return (
    <>
      <PageHeader
        title={p?.name ?? "Tâches"}
        titleRef={title}
        lead="Les listes et les tâches du collectif, hors projet. Tous les membres actifs y ont accès et peuvent s'y assigner."
        actions={p && todoset && <ToolActions todoset={todoset} hubId={p.hub_id} projectId={COLLECTIVE} singleReading={p.read_only} announce={announce} />}
      />
      {announcement !== "" && (
        <p role="status" className="sr-only">
          {announcement}
        </p>
      )}
    </>
  );
}

function Header({ data, title }: { data: ProjectTasks | undefined; title: RefObject<HTMLHeadingElement | null> }) {
  const p = data?.project;
  const todoset = data?.todoset;
  const [announcement, setAnnouncement] = useState("");
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const announce = (message: string) => {
    setAnnouncement("");
    clearTimeout(timer.current);
    timer.current = setTimeout(() => setAnnouncement(message), 50);
  };
  useEffect(() => () => clearTimeout(timer.current), []);
  // ··· sits in the header band (title / tabs), top-right, same placement as Messages GestesDeLOutil.
  return (
    <header className="flex flex-col gap-3">
      <Breadcrumb items={[{ label: "Projets", to: "/projects" }, ...(p ? [{ label: p.name, to: `/projects/${p.id}` }] : [])]} />
      <div className="flex flex-wrap items-center gap-3">
        <h1 id="titre-projet" ref={title} tabIndex={-1} className={`m-0 min-w-0 text-[clamp(2rem,6vw,2.75rem)] font-black leading-[1.08] tracking-[-.02em] text-encre [overflow-wrap:anywhere] ${focusTitleClass}`}>
          {p?.name ?? "Tâches"}
        </h1>
        {p?.read_only && <span className="rounded-full bg-tuile-ble px-2.5 py-0.5 text-pastille font-bold text-ton-attention">Lecture seule</span>}
        {p?.archived && <span className="rounded-full bg-tuile-lavande px-2.5 py-0.5 text-pastille font-bold text-encre-douce">Archivé</span>}
      </div>
      {p && <ProjectTabs projectId={p.id} current="tasks" label="Onglets du projet" known={{ messages: Boolean(p.tools.messages), documents: Boolean(p.tools.documents) }} />}
      {p && todoset && (
        <ToolActions
          todoset={todoset}
          hubId={p.hub_id}
          projectId={String(p.id)}
          singleReading={p.read_only}
          announce={announce}
        />
      )}
      {announcement !== "" && (
        <p role="status" className="sr-only">
          {announcement}
        </p>
      )}
    </header>
  );
}

function Table({ data, onEmpty, title }: { data: ProjectTasks; onEmpty: () => void; title: RefObject<HTMLElement | null> }) {
  const screen = useScreen();
  const todoset = data.todoset!;
  // #792 : les listes entièrement terminées se replient ; l'état de départ est
  // la préférence retenue par l'écran v1. Dépliées, elles reprennent leur
  // place dans l'ordre v1, sans être mises à part.
  const [showFinished, setShowFinished] = useState(todoset.shown_finished_lists);
  // Le choix est retenu par personne (PATCH …/todoset) ; s'il n'a pas pu l'être, la vue revient en arrière et le dit.
  const retain = useRetainFinishedLists(screen.projectId);
  const [finishedError, setFinishedError] = useState<string | null>(null);
  const toggleFinished = () => {
    if (retain.isPending) return;
    const wanted = !showFinished;
    setFinishedError(null);
    setShowFinished(wanted);
    retain.mutate(
      { shown: wanted, hubId: screen.hubId },
      {
        onError: (e) => {
          // En prise d'identité le serveur refuse de retenir le choix (403) : la vue bascule quand même, sans rien retenir (v1).
          if (e instanceof ApiError && e.code === "impersonation_refused") return;
          setShowFinished(!wanted);
          setFinishedError("Ton choix n'a pas pu être retenu. Réessaie.");
        },
      },
    );
  };
  // Sous un filtre, les listes terminées ne se replient plus (v1) : on montre ce qui correspond.
  const filter = !!todoset.filter;
  const nbFinished = filter ? 0 : todoset.lists.filter((l) => l.finished).length;
  const visible = showFinished || filter ? todoset.lists : todoset.lists.filter((l) => !l.finished);
  const free = todoset.free;
  const withFree = free.tasks.length > 0 || free.completed.length > 0;
  const nothing = todoset.lists.length === 0 && !withFree && !filter;
  // L'ordre des listes (v1 #738) : monter ou descendre parmi celles qu'on voit ;
  // les listes terminées repliées gardent leur place relative.
  const order = useOrderLists(screen.projectId);
  const [orderError, setOrderError] = useState<string | null>(null);
  const move = (list: TaskList, to: "haut" | "bas") => {
    if (order.isPending) return;
    const ids = visible.map((l) => l.id);
    const fresh = moveInOrder(
      todoset.lists.map((l) => l.id),
      ids,
      list.id,
      to,
    );
    if (!fresh) return;
    const rank = ids.indexOf(list.id) + (to === "haut" ? -1 : 1);
    setOrderError(null);
    order.mutate(
      { todosetId: todoset.id, ids: fresh, hubId: screen.hubId },
      {
        onSuccess: () => {
          screen.announce(`Liste « ${list.title} » déplacée : ${rank + 1} sur ${ids.length}.`);
          window.setTimeout(() => document.getElementById(`ordre-liste-${list.id}-${to === "haut" ? "haut" : "bas"}`)?.focus());
        },
        onError: (e) => setOrderError(e instanceof ApiError && e.code === "read_only_project" ? "Tu lis ce projet sans pouvoir y écrire." : "L'ordre des groupes n'a pas pu être changé. Rien n'a été modifié."),
      },
    );
  };

  const card = (l: TaskList, i: number) => <List key={l.id} list={l} rank={i} on_dark={visible.length} busy={order.isPending} onMove={(to) => move(l, to)} />;

  if (screen.grouped) {
    const withGeneral = withFree || visible.length === 0;
    const cards = visible.length + (withGeneral ? 1 : 0);
    return (
      <>
        {orderError && (
          <p role="alert" className="m-0 text-sm font-bold text-alerte">
            {orderError}
          </p>
        )}
        <div className={`grid grid-cols-1 items-start gap-5 ${cards > 1 ? "lg:grid-cols-2" : ""}`} data-testid="task-groups">
          {withGeneral && <General free={free} todosetId={todoset.id} />}
          {visible.map(card)}
        </div>
        {(!screen.singleReading || nbFinished > 0) && (
          <div className="flex flex-wrap items-start gap-x-5 gap-y-2">
            {!screen.singleReading && <NewList data={todoset} empty={false} />}
            {!screen.singleReading && (
              <Link to={`/projects/${screen.projectId}/tasks/templates`} className={`inline-flex min-h-11 items-center text-sm font-bold text-prune underline ${focusable}`}>
                Partir d'un modèle
              </Link>
            )}
            {nbFinished > 0 && (
              <button id={`listes-terminees-${todoset.id}`} type="button" aria-expanded={showFinished} onClick={toggleFinished} className={`inline-flex min-h-11 items-center text-sm font-bold text-texte-discret underline hover:text-encre ${focusable}`}>
                {showFinished ? "Masquer" : "Afficher"} {nbFinished > 1 ? `les ${nbFinished} groupes terminés` : "le groupe terminé"}
              </button>
            )}
          </div>
        )}
      </>
    );
  }

  return (
    <>
      {!screen.singleReading && !screen.collective && (
        <div className="flex flex-wrap items-center gap-x-4 text-sm">
          <Link to={`/projects/${screen.projectId}/tasks/templates`} className={`inline-flex min-h-11 items-center font-bold text-prune underline ${focusable}`}>
            Utiliser un modèle de liste
          </Link>
        </div>
      )}
      {screen.selection && screen.selection.length > 0 && (
        <GroupedBar
          ids={screen.selection}
          todoset={todoset}
          hubId={screen.hubId}
          projectId={screen.projectId}
          announce={screen.announce}
          onEmpty={onEmpty}
          after={() => window.setTimeout(() => title.current?.focus())}
        />
      )}
      {filter && todoset.lists.length === 0 && !withFree && (
        <p role="status" className="m-0 text-encre-douce">
          Aucune tâche ne correspond à « {todoset.filter} ».
        </p>
      )}
      {screen.inReact && screen.moveTool && !screen.singleReading && (
        <MoveLists
          todosetId={todoset.id}
          hubId={screen.hubId}
          projectId={screen.projectId}
          nbLists={todoset.lists.length}
          destinations={todoset.destinations ?? []}
          announce={screen.announce}
        />
      )}
      {orderError && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {orderError}
        </p>
      )}
      {!screen.singleReading && <NewList data={todoset} empty={nothing} />}

      {withFree && (
        <section aria-label="Tâches libres" className="flex flex-col">
          <Rows tasks={free.tasks} fallbacks={[`ajout-libres-${todoset.id}`, `pli-libres-${todoset.id}`]} containerId={free.list_id ?? undefined} />
          <Completed block={`libres-${todoset.id}`} tasks={free.completed} fallbacks={[`ajout-libres-${todoset.id}`]} />
        </section>
      )}
      {!screen.singleReading && <Addition container={{ kind: "libre", todosetId: todoset.id }} name="les tâches libres" />}

      {nothing && screen.singleReading && (
        <EmptyState title="Pas encore de tâche" sentence={screen.collective ? "Les tâches du collectif apparaîtront ici." : "Les tâches de ce projet apparaîtront ici."} />
      )}

      {nbFinished > 0 && (
        <div>
          <button
            id={`listes-terminees-${todoset.id}`}
            type="button"
            aria-expanded={showFinished}
            aria-describedby={finishedError ? `erreur-terminees-${todoset.id}` : undefined}
            onClick={toggleFinished}
            className={`${buttonClass} rounded-full border border-encre/14 bg-white text-sm font-normal text-encre-douce hover:text-encre`}
          >
            {showFinished
              ? nbFinished > 1
                ? `Masquer les ${nbFinished} listes terminées`
                : "Masquer la liste terminée"
              : nbFinished > 1
                ? `Afficher les ${nbFinished} listes terminées`
                : "Afficher la liste terminée"}
          </button>
          {finishedError && (
            <p id={`erreur-terminees-${todoset.id}`} role="alert" className="m-0 text-sm font-bold text-alerte">
              {finishedError}
            </p>
          )}
        </div>
      )}

      {visible.map(card)}
    </>
  );
}

// « Me notifier… » (v1 ISC-890) and « Copier le lien » behind ···, same pattern as Messages GestesDeLOutil.
const itemMenu = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre hover:bg-survol-liste ${focusable}`;

export function ToolActions({
  todoset,
  hubId,
  projectId,
  singleReading,
  announce,
}: {
  todoset: TodosetProject;
  hubId: number;
  projectId: string;
  singleReading: boolean;
  announce: (message: string) => void;
}) {
  const follow = useToolSubscription(projectId);
  const [subscriber, setSubscriber] = useState(todoset.subscriber ?? false);
  const [error, setError] = useState<string | null>(null);
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  useKeepInViewport(list, open);
  const idMenu = useId();
  useEffect(() => setSubscriber(todoset.subscriber ?? false), [todoset.subscriber]);

  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!list.current?.contains(target) && !trigger.current?.contains(target)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open]);

  useEffect(() => {
    if (!open) return;
    list.current?.querySelector<HTMLElement>('[role="menuitem"]')?.focus();
  }, [open]);

  const close = () => {
    setOpen(false);
    trigger.current?.focus();
  };

  const items = () => [...(list.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const onKey = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") go(i + 1);
    else if (e.key === "ArrowUp") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      close();
    }
  };

  const toggle = () => {
    if (follow.isPending) return;
    const wanted = !subscriber;
    setError(null);
    setOpen(false);
    trigger.current?.focus();
    follow.mutate(
      { todosetId: todoset.id, suivre: wanted, hubId },
      {
        onSuccess: () => {
          setSubscriber(wanted);
          announce(wanted ? "Tu seras notifié·e quand des tâches sont ajoutées." : "Tu ne seras plus notifié·e quand des tâches sont ajoutées.");
        },
        onError: () => setError("Ton choix n'a pas pu être retenu. Réessaie."),
      },
    );
  };

  const copy = () => {
    setOpen(false);
    trigger.current?.focus();
    copyText(window.location.href, announce);
  };

  return (
    <div className="flex flex-col items-end gap-2">
      <div className="relative">
        <button
          ref={trigger}
          type="button"
          aria-haspopup="menu"
          aria-expanded={open}
          aria-controls={open ? idMenu : undefined}
          aria-label="Plus d'actions"
          title="Plus d'actions"
          onClick={() => setOpen((o) => !o)}
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focusable}`}
        >
          <span aria-hidden="true">···</span>
        </button>
        {open && (
          <div
            ref={list}
            id={idMenu}
            role="menu"
            aria-label="Plus d'actions"
            onKeyDown={onKey}
            className="absolute right-0 top-full z-20 mt-1 w-72 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
          >
            {!singleReading && (
              <button type="button" role="menuitem" aria-pressed={subscriber} aria-disabled={follow.isPending || undefined} onClick={toggle} className={itemMenu}>
                {subscriber ? "Ne plus me notifier quand des tâches sont ajoutées" : "Me notifier quand des tâches sont ajoutées"}
              </button>
            )}
            <button type="button" role="menuitem" onClick={copy} className={itemMenu}>
              Copier le lien
            </button>
          </div>
        )}
      </div>
      {error && (
        <p role="alert" className="m-0 w-full text-right text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

// List-card ··· : move/copy, add group, reorder, same keyboard menu pattern as tool GestesDeLOutil.
function ListActionMenu({
  triggerRef,
  ariaLabel,
  list,
  rank,
  on_dark: on,
  busy,
  onMove,
  onAddGroup,
  onTransform,
}: {
  triggerRef: RefObject<HTMLButtonElement | null>;
  ariaLabel: string;
  list: TaskList;
  rank: number;
  on_dark: number;
  busy: boolean;
  onMove: (to: "haut" | "bas") => void;
  onAddGroup: () => void;
  onTransform?: () => void;
}) {
  const screen = useScreen();
  const [open, setOpen] = useState(false);
  const menu = useRef<HTMLDivElement>(null);
  useKeepInViewport(menu, open);
  const idMenu = useId();
  const first = rank === 0;
  const last = rank === on - 1;
  const withOrder = on >= 2;

  useEffect(() => {
    if (!open) return;
    const outside = (e: MouseEvent) => {
      const target = e.target as Node;
      if (!menu.current?.contains(target) && !triggerRef.current?.contains(target)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open, triggerRef]);

  useEffect(() => {
    if (!open) return;
    menu.current?.querySelector<HTMLElement>('[role="menuitem"]')?.focus();
  }, [open]);

  const close = () => {
    setOpen(false);
    triggerRef.current?.focus();
  };

  const items = () => [...(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];

  const onKey = (e: KeyboardEvent<HTMLDivElement>) => {
    const l = items();
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      e.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (e.key === "ArrowDown") go(i + 1);
    else if (e.key === "ArrowUp") go(i - 1);
    else if (e.key === "Home") go(0);
    else if (e.key === "End") go(l.length - 1);
    else if (e.key === "Escape" || e.key === "Tab") {
      e.preventDefault();
      close();
    }
  };

  return (
    <div className="relative flex-none">
      <button
        ref={triggerRef}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? idMenu : undefined}
        aria-label={ariaLabel}
        title={ariaLabel}
        onClick={() => setOpen((o) => !o)}
        className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste ${focusable}`}
      >
        <span aria-hidden="true">···</span>
      </button>
      {open && (
        <div
          ref={menu}
          id={idMenu}
          role="menu"
          aria-label={ariaLabel}
          onKeyDown={onKey}
          className="absolute right-0 top-full z-20 mt-1 w-64 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
        >
          <Link
            role="menuitem"
            to={`${screen.toList(list.id)}#gestes-de-l-element`}
            onClick={() => setOpen(false)}
            className={`${itemMenu} no-underline`}
          >
            Déplacer ou copier <span className="sr-only">{screen.grouped ? "le groupe" : "la liste"} {list.title}</span>
          </Link>
          {screen.migratable && (
            <Link role="menuitem" to={`${screen.toList(list.id)}#deplacer-vers-taches`} onClick={() => setOpen(false)} className={`${itemMenu} no-underline`}>
              Déplacer vers Tâches <span className="sr-only">la liste {list.title}</span>
            </Link>
          )}
          {!screen.grouped && (
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                onAddGroup();
              }}
              className={itemMenu}
            >
              Ajouter un groupe <span className="sr-only">à la liste {list.title}</span>
            </button>
          )}
          {onTransform && !screen.grouped && (
            <button
              type="button"
              role="menuitem"
              onClick={() => {
                setOpen(false);
                onTransform();
              }}
              className={itemMenu}
            >
              Transformer en groupe d'une autre liste
            </button>
          )}
          {withOrder && (
            <>
              <button
                id={`ordre-liste-${list.id}-haut`}
                type="button"
                role="menuitem"
                aria-disabled={first || busy || undefined}
                aria-label={`Monter ${screen.grouped ? "le groupe" : "la liste"} ${list.title}`}
                onClick={() => {
                  if (first || busy) return;
                  onMove("haut");
                }}
                className={`${itemMenu} aria-disabled:opacity-40`}
              >
                Monter
              </button>
              <button
                id={`ordre-liste-${list.id}-bas`}
                type="button"
                role="menuitem"
                aria-disabled={last || busy || undefined}
                aria-label={`Descendre ${screen.grouped ? "le groupe" : "la liste"} ${list.title}`}
                onClick={() => {
                  if (last || busy) return;
                  onMove("bas");
                }}
                className={`${itemMenu} aria-disabled:opacity-40`}
              >
                Descendre
              </button>
            </>
          )}
        </div>
      )}
    </div>
  );
}

function List({
  list,
  rank,
  on_dark: on,
  busy,
  onMove,
}: {
  list: TaskList;
  rank: number;
  on_dark: number;
  busy: boolean;
  onMove: (to: "haut" | "bas") => void;
}) {
  const screen = useScreen();
  // Les gestes d'organisation (groupes, ordre) vivent dans l'onglet du projet.
  const organize = screen.inReact && !screen.singleReading;
  const titleId = `liste-${list.id}`;
  const withGroups = list.groups.length > 0;
  const addition = !screen.singleReading && <Addition container={{ kind: "liste", id: list.id }} name={`la liste « ${list.title} »`} />;
  const [openGroup, setOpenGroup] = useState(false);
  const [transformation, setTransformation] = useState(false);
  const other = (screen.otherLists ?? []).filter((l) => l.id !== list.id);
  // Double clic sur le nom : on le change sur place.
  const [renaming, setRenaming] = useState(false);
  const renameList = useUpdateTodolist(screen.projectId, list.id);
  const menuTrigger = useRef<HTMLButtonElement>(null);
  const ListTitle = screen.level === 3 ? "h3" : "h2";
  const GroupTitle = screen.level === 3 ? "h4" : "h3";
  const menuLabel = `Actions ${screen.grouped ? "du groupe" : "de la liste"} ${list.title}`;
  const remaining = list.tasks.length + list.groups.reduce((n, g) => n + g.tasks.length, 0);
  return (
    <section aria-labelledby={titleId} className={screen.grouped ? groupCard : "flex flex-col rounded-2xl border border-encre/10 bg-white px-4 py-3 shadow-sm sm:px-6"}>
      <div className={`flex items-start justify-between gap-2 ${screen.grouped ? "-mr-2.5" : ""}`}>
        <ListTitle id={titleId} tabIndex={-1} className={`m-0 min-w-0 flex-1 ${screen.grouped ? "text-lg" : "text-xl"} font-black text-encre [overflow-wrap:anywhere] ${focusTitleClass}`}>
          {screen.inReact && renaming ? (
            <EditingTitle
              value={list.title}
              label={`Nom de la liste ${list.title}`}
              className="text-xl font-black"
              onClose={() => setRenaming(false)}
              save={(title, end) =>
                renameList.mutate(
                  { hubId: screen.hubId, title },
                  { onSuccess: () => screen.announce(`Liste renommée « ${title} ».`), onError: () => screen.announce("La liste n'a pas pu être renommée."), onSettled: end },
                )
              }
            />
          ) : screen.inReact ? (
            <ClickDoubleLink
              to={screen.toList(list.id)}
              onDoubleClick={screen.singleReading ? undefined : () => setRenaming(true)}
              className={`inline-flex min-h-11 items-center text-encre no-underline hover:underline ${focusable}`}
            >
              {list.title}
            </ClickDoubleLink>
          ) : (
            <a href={openRecording(list.id)} className={`inline-flex min-h-11 items-center text-encre no-underline hover:underline ${focusable}`}>
              {list.title}
            </a>
          )}
        </ListTitle>
        {screen.grouped && <Remaining n={remaining} alone={!organize} />}
        {organize && (
          <ListActionMenu
            triggerRef={menuTrigger}
            ariaLabel={menuLabel}
            list={list}
            rank={rank}
            on_dark={on}
            busy={busy}
            onMove={onMove}
            onAddGroup={() => setOpenGroup(true)}
            onTransform={other.length > 0 ? () => setTransformation(true) : undefined}
          />
        )}
      </div>
      {list.description && <p className="m-0 mt-1 text-sm text-texte-discret [overflow-wrap:anywhere]">{list.description}</p>}
      {organize && (
        <AddGroup
          listId={list.id}
          titleList={list.title}
          hubId={screen.hubId}
          projectId={screen.projectId}
          announce={screen.announce}
          opened={openGroup}
          onOpenChange={setOpenGroup}
          withoutButton
          focusBack={menuTrigger}
        />
      )}
      {organize && transformation && (
        <TransformInGroup
          list={list}
          other={other}
          withDescription={!!list.description}
          hubId={screen.hubId}
          projectId={screen.projectId}
          announce={screen.announce}
          onClose={() => {
            setTransformation(false);
            window.setTimeout(() => menuTrigger.current?.focus());
          }}
          onDone={(target) => {
            setTransformation(false);
            window.setTimeout(() => document.getElementById(`liste-${target}`)?.focus());
          }}
        />
      )}
      <Rows tasks={list.tasks} fallbacks={[`ajout-${list.id}`, `pli-${list.id}`, titleId]} containerId={list.id} />
      {/* Comme la v1 : avec des groupes, l'ajout de la liste remonte sous ses tâches non groupées. */}
      {withGroups && addition}
      {list.groups.map((g) => (
        <div key={g.id} className="mt-3 flex flex-col">
          <GroupHeader g={g} listId={list.id} siblings={list.groups} Title={GroupTitle} />
          <Rows tasks={g.tasks} fallbacks={[`ajout-${g.id}`, `ajout-${list.id}`, `pli-${list.id}`, `groupe-${g.id}`]} containerId={g.id} />
          {!screen.singleReading && <Addition container={{ kind: "liste", id: g.id }} name={`le groupe « ${g.title} »`} />}
        </div>
      ))}
      <Completed block={String(list.id)} tasks={list.completed} fallbacks={[`ajout-${list.id}`, titleId]} />
      {!withGroups && addition}
    </section>
  );
}

// Les cartes de la liste d'une activité : un groupe par carte, ce qui reste à faire en tête.
const groupCard = "flex min-w-0 flex-col rounded-carte bg-white px-[22px] pb-3 pt-2.5 shadow-carte-douce";

function Remaining({ n, alone }: { n: number; alone: boolean }) {
  return <span className={`inline-flex min-h-11 flex-none items-center text-sm text-texte-discret ${alone ? "mr-2.5" : ""}`}>{n === 0 ? "Tout est fait" : `${n} à faire`}</span>;
}

// Les tâches d'une activité qui ne sont dans aucun groupe.
function General({ free, todosetId }: { free: TodosetProject["free"]; todosetId: number }) {
  const screen = useScreen();
  const Title = screen.level === 3 ? "h3" : "h2";
  const nothing = free.tasks.length === 0 && free.completed.length === 0;
  return (
    <section aria-labelledby={`general-${todosetId}`} className={groupCard}>
      <div className="flex items-start justify-between gap-2">
        <Title id={`general-${todosetId}`} tabIndex={-1} className={`m-0 flex min-h-11 items-center text-lg font-black text-encre ${focusTitleClass}`}>
          Général
        </Title>
        {!nothing && <Remaining n={free.tasks.length} alone={false} />}
      </div>
      {nothing && <p className="m-0 pb-2 text-courant text-texte-discret">Aucune tâche pour l'instant.</p>}
      <Rows tasks={free.tasks} fallbacks={[`ajout-libres-${todosetId}`, `general-${todosetId}`]} containerId={free.list_id ?? undefined} />
      <Completed block={`libres-${todosetId}`} tasks={free.completed} fallbacks={[`ajout-libres-${todosetId}`, `general-${todosetId}`]} />
      {!screen.singleReading && <Addition container={{ kind: "libre", todosetId }} name="les tâches sans groupe" />}
    </section>
  );
}

// L'en-tête d'un groupe : son nom (double clic pour le changer) et son menu
// (renommer, monter, descendre, transformer en liste, archiver).
export function GroupHeader({
  g,
  listId,
  siblings,
  Title,
  step,
}: {
  g: TaskGroup;
  listId: number;
  siblings: TaskGroup[];
  Title: "h2" | "h3" | "h4";
  // The groups of a mini-project are its steps: the whole title folds and unfolds the step.
  step?: { state: string; count: string; open: boolean; onToggle: () => void };
}) {
  const screen = useScreen();
  const organize = screen.inReact && !screen.singleReading;
  const [renaming, setRenaming] = useState(false);
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const idMenu = useId();
  const rename = useRenameGroup(screen.projectId);
  const archive = useArchiveGroup(screen.projectId);
  const order = useOrderGroups(screen.projectId);
  const promote = usePromote(screen.projectId, screen.hubId, screen.announce);
  const ids = siblings.map((x) => x.id);
  const rank = ids.indexOf(g.id);
  const of = step ? `de l'étape ${g.title}` : `du groupe ${g.title}`;
  const label = `Actions ${of}`;
  const named = step ? `Étape « ${g.title} »` : `Groupe « ${g.title} »`;
  const e = step ? "e" : "";
  const close = (render: boolean) => {
    setOpen(false);
    if (render) window.setTimeout(() => trigger.current?.focus());
  };
  const toList = () => window.setTimeout(() => (document.getElementById(`liste-${listId}`) ?? document.querySelector<HTMLElement>("h1"))?.focus());
  const move = (to: "haut" | "bas") => {
    if (order.isPending) return;
    const fresh = moveInOrder(ids, ids, g.id, to);
    if (!fresh) return;
    order.mutate(
      { listId: listId, ids: fresh, hubId: screen.hubId },
      {
        onSuccess: () => screen.announce(`${named} déplacé${e} : ${fresh.indexOf(g.id) + 1} sur ${ids.length}.`),
        onError: () => screen.announce("L'ordre des groupes n'a pas pu être changé. Rien n'a été modifié."),
      },
    );
  };
  return (
    <div className={`flex items-center justify-between ${step ? "group/etape relative gap-1" : "gap-2"}`}>
      <Title id={`groupe-${g.id}`} tabIndex={-1} className={`m-0 min-w-0 flex-1 text-base font-bold text-encre [overflow-wrap:anywhere] ${focusTitleClass}`}>
        {renaming ? (
          <EditingTitle
            value={g.title}
            label={`Nom ${of}`}
            className="text-base font-bold"
            onClose={() => setRenaming(false)}
            save={(title, end) =>
              rename.mutate(
                { groupId: g.id, title, hubId: screen.hubId },
                { onSuccess: () => screen.announce(`${step ? "Étape renommée" : "Groupe renommé"} « ${title} ».`), onError: () => screen.announce(step ? "L'étape n'a pas pu être renommée." : "Le groupe n'a pas pu être renommé."), onSettled: end },
              )
            }
          />
        ) : (
          step ? (
            <button type="button" aria-expanded={step.open} onClick={step.onToggle} className={`flex min-h-11 w-full items-center gap-2 rounded-ligne text-left text-lg font-black text-encre ${focusable}`}>
              <span className="min-w-0 flex-1 leading-tight">
                <span className="sr-only">{`${step.state} : `}</span>
                {g.title}
                <span className="sr-only">, </span>
              </span>
              <span className="flex-none text-sm font-normal text-texte-discret">{step.count}</span>
              <span aria-hidden="true" className="inline-flex text-texte-discret">
                <Icon name={step.open ? "chevronDown" : "chevronRight"} size={16} />
              </span>
            </button>
          ) : (
          <span onDoubleClick={organize ? () => setRenaming(true) : undefined} className="inline-flex min-h-11 items-center">
            {g.title}
          </span>
          )
        )}
      </Title>
      {organize && (
        <div className={`flex-none ${step ? "max-sm:relative sm:absolute sm:-right-9 sm:top-0 sm:z-10" : "relative"} ${step && !open ? `sm:opacity-0 sm:focus-within:opacity-100 sm:group-hover/etape:opacity-100 ${step.open ? "" : "max-sm:hidden"}` : ""}`}>
          <button
            ref={trigger}
            type="button"
            aria-haspopup="menu"
            aria-expanded={open}
            aria-controls={open ? idMenu : undefined}
            aria-label={label}
            title={label}
            onClick={() => setOpen((o) => !o)}
            className={`inline-flex h-9 w-9 items-center justify-center rounded-lg text-lg leading-none text-texte-discret hover:bg-survol-liste ${focusable}`}
          >
            <span aria-hidden="true">···</span>
          </button>
          <ContextualMenu id={idMenu} opened={open} label={label} triggerRef={trigger} onClose={close}>
            <button
              type="button"
              role="menuitem"
              className={contextualMenuItemClass}
              onClick={() => {
                close(false);
                setRenaming(true);
              }}
            >
              {step ? "Renommer l'étape" : "Renommer le groupe"}
            </button>
            {ids.length > 1 && (
              <>
                <button
                  type="button"
                  role="menuitem"
                  aria-disabled={rank === 0 || order.isPending || undefined}
                  className={contextualMenuItemClass}
                  onClick={() => {
                    if (rank === 0) return;
                    close(true);
                    move("haut");
                  }}
                >
                  Monter
                </button>
                <button
                  type="button"
                  role="menuitem"
                  aria-disabled={rank === ids.length - 1 || order.isPending || undefined}
                  className={contextualMenuItemClass}
                  onClick={() => {
                    if (rank === ids.length - 1) return;
                    close(true);
                    move("bas");
                  }}
                >
                  Descendre
                </button>
              </>
            )}
            <button
              type="button"
              role="menuitem"
              aria-disabled={promote.inProgress || undefined}
              className={contextualMenuItemClass}
              onClick={() => {
                close(false);
                promote.launch(g, toList);
              }}
            >
              Transformer en liste
            </button>
            <button
              type="button"
              role="menuitem"
              aria-disabled={archive.isPending || undefined}
              className={contextualMenuItemClass}
              onClick={() => {
                if (archive.isPending) return;
                close(false);
                archive.mutate(
                  { groupId: g.id, hubId: screen.hubId },
                  {
                    onSuccess: () => {
                      screen.announce(`${named} archivé${e}.`);
                      toList();
                    },
                    onError: () => screen.announce(`${step ? "L'étape" : "Le groupe"} « ${g.title} » n'a pas pu être archivé${e}.`),
                  },
                );
              }}
            >
              {step ? "Archiver l'étape" : "Archiver le groupe"}
            </button>
          </ContextualMenu>
        </div>
      )}
    </div>
  );
}

// La liste seule, sous le H1 de sa page : ses tâches, ses groupes (titres de
// niveau 2), l'ajout, puis les accomplies VISIBLES, sans pli (v1 todolists/show).
function SingleList({ list }: { list: TaskList }) {
  const screen = useScreen();
  const withGroups = list.groups.length > 0;
  const addition = !screen.singleReading && <Addition container={{ kind: "liste", id: list.id }} name={`la liste « ${list.title} »`} />;
  return (
    <div className="flex flex-col">
      <Rows tasks={list.tasks} fallbacks={[`ajout-${list.id}`]} containerId={list.id} />
      {withGroups && addition}
      {list.groups.map((g) => (
        <section key={g.id} aria-labelledby={`groupe-${g.id}`} className="mt-3 flex flex-col">
          <GroupHeader g={g} listId={list.id} siblings={list.groups} Title="h2" />
          <Rows tasks={g.tasks} fallbacks={[`ajout-${g.id}`, `ajout-${list.id}`, `groupe-${g.id}`]} containerId={g.id} />
          {!screen.singleReading && <Addition container={{ kind: "liste", id: g.id }} name={`le groupe « ${g.title} »`} />}
        </section>
      ))}
      {!withGroups && addition}
      {list.completed.length > 0 && (
        <section aria-labelledby={`accomplies-${list.id}`} className="mt-4 flex flex-col">
          <h2 id={`accomplies-${list.id}`} tabIndex={-1} className={`m-0 text-sm font-bold uppercase tracking-wide text-ton-succes ${focusTitleClass}`}>
            Accomplies
          </h2>
          <Rows tasks={list.completed} fallbacks={[`accomplies-${list.id}`, `ajout-${list.id}`]} />
        </section>
      )}
    </div>
  );
}

// « Nouvelle liste » (v1 todosets/_new_list_form) : un nom, une description
// facultative. Créée, la liste prend sa place dans l'onglet, et le focus son titre.
// `vide` : rien à montrer encore, le déclencheur est alors l'état vide du design system.
function NewList({ data, empty }: { data: TodosetProject; empty: boolean }) {
  const screen = useScreen();
  const create = useCreateTodolist(screen.projectId);
  const ids = useId();
  const [open, setOpen] = useState(false);
  const [name, setName] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const [target, setTarget] = useState<string | null>(null);
  const trigger = useRef<HTMLDivElement>(null);
  const field = useRef<HTMLInputElement>(null);
  const editor = useRef<EditorHandle>(null);
  const words = screen.grouped ? NEW_GROUP : NEW_LIST;
  const closeAgain = useRef(false);

  useEffect(() => {
    if (open) field.current?.focus();
    else if (closeAgain.current) {
      closeAgain.current = false;
      trigger.current?.querySelector("button")?.focus();
    }
  }, [open]);

  // La liste créée apparaît au rechargement de l'onglet : son titre prend le
  // focus dès qu'il est rendu.
  useEffect(() => {
    if (target === null) return;
    const el = document.getElementById(target);
    if (!el) return;
    el.focus();
    setTarget(null);
  }, [target, data]);

  const close = () => {
    closeAgain.current = true;
    setOpen(false);
    setName("");
    setError(null);
  };

  const fail = (text: string) => {
    setError(text);
    setNError((n) => n + 1);
    field.current?.focus();
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (create.isPending) return;
    const title = name.trim();
    if (!title) return fail(words.missing);
    setError(null);
    create.mutate(
      { todosetId: data.id, hubId: screen.hubId, title: title, description: editor.current?.html() ?? "" },
      {
        onSuccess: (r) => {
          setOpen(false);
          setName("");
          screen.announce(words.created(title));
          setTarget(`liste-${r.recording.id}`);
        },
        onError: (err) =>
          fail(
            err instanceof ApiError && err.code === "read_only_project"
              ? "Tu lis ce projet sans pouvoir y écrire."
              : words.failed,
          ),
      },
    );
  };

  if (!open && empty) {
    return (
      <div ref={trigger}>
        <EmptyState
          title="Pas encore de tâche"
          sentence="Et si tu créais la première liste ? Tu peux aussi ajouter une tâche seule, juste en dessous."
          action={{ label: "Nouvelle liste", onClick: () => setOpen(true) }}
        />
      </div>
    );
  }

  if (!open) {
    return (
      <div ref={trigger} data-help="tasks-new-list">
        <button
          type="button"
          onClick={() => setOpen(true)}
          className={
            screen.grouped
              ? `inline-flex min-h-11 items-center gap-1.5 text-sm font-bold text-prune underline ${focusable}`
              : `${buttonClass.replace("rounded-full", "rounded-icone")} bg-vert-action px-4 text-white hover:bg-vert-action-fort focus-visible:outline-offset-2`
          }
        >
          {words.title}
        </button>
      </div>
    );
  }

  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          close();
        }
      }}
      aria-label={words.title}
      className="flex basis-full flex-col gap-4 rounded-2xl border border-encre/10 bg-white px-4 py-4 shadow-sm sm:px-6"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className="text-sm font-bold text-encre">
          {words.name}
        </label>
        <input
          ref={field}
          id={`${ids}-nom`}
          type="text"
          value={name}
          autoComplete="off"
          maxLength={500}
          readOnly={create.isPending}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${ids}-erreur` : undefined}
          onChange={(e) => setName(e.target.value)}
          className={`min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-base font-bold text-encre sm:text-[15px] ${focusable}`}
        />
        {error && (
          <p key={nError} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
      </div>
      {!screen.grouped && <Body ids={ids} editor={editor} initial="" label="Description (facultative)" />}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="submit"
          aria-disabled={create.isPending || undefined}
          className={`${buttonClass} bg-vert-action px-4 text-white focus-visible:outline-offset-2 aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          {create.isPending ? "Création…" : words.create}
        </button>
        <button type="button" onClick={close} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

const NEW_LIST = {
  title: "Nouvelle liste",
  name: "Nom de la liste",
  create: "Créer la liste",
  missing: "Donne un nom à la liste.",
  failed: "La liste n'a pas pu être créée. Réessaie.",
  created: (t: string) => `Liste « ${t} » créée.`,
};
const NEW_GROUP = {
  title: "Nouveau groupe",
  name: "Nom du groupe",
  create: "Créer le groupe",
  missing: "Donne un nom au groupe.",
  failed: "Le groupe n'a pas pu être créé. Réessaie.",
  created: (t: string) => `Groupe « ${t} » créé.`,
};

// `containerId` : la liste ou le groupe où vivent ces tâches, pour « Insérer une tâche » sous l'une d'elles
// (absent des accomplies repliées : une tâche née « à faire » n'a pas sa place sous une accomplie).
// Sous le glisser-déposer, la liste est aussi une zone de dépôt (`data-drop`), même vide pendant le geste.
export function Rows({ tasks, fallbacks, containerId }: { tasks: ProjectTask[]; fallbacks: string[]; containerId?: number }) {
  const g = useDrag();
  const upload = g.active && containerId !== undefined;
  const held = upload && g.order?.[containerId!];
  let shown = held ? held.map((id) => g.byId.get(id)).filter((t): t is ProjectTask => Boolean(t)) : tasks;
  if (upload && g.dragged) shown = shown.filter((t) => t.id !== g.dragged!.task.id);
  const fingerprint = upload && g.dragged && g.target?.containerId === containerId ? Math.min(g.target.index, shown.length) : -1;
  if (shown.length === 0 && !(upload && g.dragged)) return null;
  const rows = shown.map((t) => <Row key={t.id} t={t} neighbours={shown} fallbacks={fallbacks} containerId={containerId} />);
  if (fingerprint >= 0) rows.splice(fingerprint, 0, <Fingerprint key="empreinte" height={g.dragged!.height} />);
  return (
    <ul
      data-drop={upload ? containerId : undefined}
      className={`m-0 list-none p-0 ${upload && g.dragged && shown.length === 0 && fingerprint < 0 ? "min-h-11 rounded-xl border-2 border-dashed border-encre/10" : ""}`}
    >
      {rows}
    </ul>
  );
}

// Les accomplies d'un bloc, repliées par défaut (v1 : « N accomplies »).
export function Completed({ block, tasks, fallbacks }: { block: string; tasks: ProjectTask[]; fallbacks: string[] }) {
  const [open, setOpen] = useState(false);
  const { grouped } = useScreen();
  if (tasks.length === 0) return null;
  // Dans une activité, deux ou trois tâches faites se lisent sans geste, barrées, au pied du groupe.
  if (grouped && tasks.length <= 3) return <Rows tasks={tasks} fallbacks={fallbacks} />;
  const account = tasks.length > 1 ? `les ${tasks.length} tâches faites` : "la tâche faite";
  return (
    <details className="group mt-1" open={open} onToggle={(e) => setOpen(e.currentTarget.open)}>
      <summary id={`pli-${block}`} className={`inline-flex min-h-11 cursor-pointer items-center gap-2 text-texte-discret hover:text-encre ${focusable}`}>
        <span aria-hidden="true" className="inline-flex w-11 justify-center text-ton-succes transition-transform group-open:rotate-90">
          ›
        </span>
        {open ? `Masquer ${account}` : `Afficher ${account}`}
      </summary>
      <Rows tasks={tasks} fallbacks={[`pli-${block}`, ...fallbacks]} />
    </details>
  );
}

function Row({ t, neighbours, fallbacks, containerId }: { t: ProjectTask; neighbours: ProjectTask[]; fallbacks: string[]; containerId?: number }) {
  const screen = useScreen();
  const drag = useDrag();
  const row = useRef<HTMLLIElement>(null);
  const handle = useRef<HTMLButtonElement>(null);
  // La poignée : glisser la ligne, ou cliquer pour son menu (modifier, déplacer, archiver, supprimer).
  const withHandle = drag.active && containerId !== undefined && !t.completed;
  const [renaming, setRenaming] = useState(false);
  const [panel, setPanel] = useState<"deplacer" | "supprimer" | "assigner" | null>(null);
  const rename = useUpdateTodo(screen.projectId, t.id);
  // « Insérer une tâche » sous celle-ci (v1 `apres`) : le formulaire s'ouvre juste dessous.
  const [insertion, setInsertion] = useState(false);
  const insertionTrigger = useRef<HTMLButtonElement>(null);
  const afterInsertion = useFocusAfter();
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, !t.completed);
  const canInsert = !screen.grouped && containerId !== undefined && !screen.singleReading && !t.completed;
  const inProgress = screen.inProgress?.id === t.id;
  const checked = completing || (inProgress ? screen.inProgress!.done : t.completed);
  const overdue = !t.completed && !!t.due_on && gapInDays(t.due_on, screen.date) < 0;
  useEffect(() => {
    if (screen.failure === t.id) cancel();
  }, [screen.failure, t.id, cancel]);
  const box = (
    <span
      aria-hidden="true"
      className={`flex h-5 w-5 items-center justify-center rounded-md border-2 text-xs font-black ${checked ? "border-ton-succes/40 bg-ton-succes text-white" : "border-filet-champ"} ${flourish.box}`}
    >
      {checked ? "✓" : ""}
    </span>
  );
  const check = () => {
    if (screen.busy || completing) return;
    const focusAtClick = document.activeElement;
    if (t.completed) screen.toggle(t, neighbours, fallbacks, focusAtClick);
    else begin(() => screen.toggle(t, neighbours, fallbacks, focusAtClick));
  };

  const closePanel = () => {
    const from = panel;
    setPanel(null);
    window.setTimeout(() => (from === "assigner" && assignButton.current ? assignButton.current : handle.current)?.focus());
  };
  const assignButton = useRef<HTMLButtonElement>(null);
  const canAssign = screen.inReact && !screen.singleReading && !t.completed && screen.people.length > 0;

  return (
    <li ref={row} data-todo={containerId !== undefined ? t.id : undefined} className={`group/ligne relative flex flex-wrap items-start gap-2 ${screen.grouped ? "border-b border-encre/8 py-1" : "py-0.5"} ${flourish.row}`}>
      {withHandle && (
        <TaskHandle
          t={t}
          handle={handle}
          onPointerDown={(e) => row.current && drag.start(e, t, containerId!, row.current)}
          hasDragged={drag.hasDragged}
          onEdit={() => setRenaming(true)}
          onPanel={setPanel}
        />
      )}
      {t.completable && !screen.singleReading ? (
        <button
          id={`case-${t.id}`}
          type="button"
          role="checkbox"
          aria-checked={checked}
          aria-label={t.title}
          aria-disabled={screen.busy || completing || undefined}
          aria-describedby={screen.failure === t.id ? `erreur-${t.id}` : undefined}
          onClick={check}
          className={`-ml-3 flex h-11 w-11 flex-none items-center justify-center rounded-lg aria-disabled:cursor-wait ${focusable}`}
        >
          {box}
        </button>
      ) : t.completable ? (
        <span role="img" aria-label={t.completed ? "Tâche accomplie" : "Tâche à faire"} className="-ml-3 flex h-11 w-11 flex-none items-center justify-center">
          {box}
        </span>
      ) : (
        // Une série : ↻ à la place de la case, nommé par sa règle (v1 `recurrence_label`).
        <span
          role="img"
          aria-label={t.recurrence?.label ?? "Tâche récurrente"}
          title={t.recurrence?.label ?? "Tâche récurrente"}
          className="-ml-3 flex h-11 w-11 flex-none items-center justify-center text-lg text-encre"
        >
          ↻
        </span>
      )}
      <div className="flex min-w-0 flex-1 flex-col gap-x-2 pb-1 sm:flex-row sm:flex-wrap sm:items-center sm:pb-0">
        {renaming ? (
          <EditingTitle
            value={t.title}
            label={`Titre de la tâche ${t.title}`}
            onClose={() => setRenaming(false)}
            save={(title, end) =>
              rename.mutate(
                { hubId: screen.hubId, fields: { title } },
                { onSuccess: () => screen.announce(`Tâche renommée « ${title} ».`), onError: () => screen.announce("La tâche n'a pas pu être renommée."), onSettled: end },
              )
            }
          />
        ) : (
          <TaskLink
            id={t.id}
            onDoubleClick={screen.singleReading || !screen.inReact ? undefined : () => setRenaming(true)}
            className={`inline-flex min-h-11 min-w-0 items-center leading-snug [overflow-wrap:anywhere] hover:underline ${screen.grouped ? "py-[11px]" : "py-1"} ${t.completed || completing ? "text-texte-discret" : "text-encre"} ${screen.grouped && t.completed ? "line-through" : "no-underline"} ${focusable} ${flourish.title}`}
          >
            {t.title}
          </TaskLink>
        )}
        {screen.grouped && t.origin ? (
          <OriginLine origin={t.origin}>
            <Badges t={t} overdue={overdue} />
          </OriginLine>
        ) : (
          <Badges t={t} overdue={overdue} />
        )}
        {screen.failure === t.id && (
          <p id={`erreur-${t.id}`} className="m-0 basis-full text-sm text-alerte">
            Ça n'a pas marché. Réessaie.
          </p>
        )}
      </div>
      {screen.grouped && t.due_on && (
        <span className={`inline-flex min-h-11 flex-none items-center text-[13.5px] font-bold ${t.completed ? "text-texte-discret" : overdue ? "text-ton-erreur" : "text-ton-attention"}`}>
          <span className="sr-only">{overdue ? "En retard, échéance : " : "Échéance : "}</span>
          {t.completed ? jjmm(t.due_on) : dueDate(t.due_on, screen.date)}
        </span>
      )}
      {screen.grouped && !canAssign && t.assignees.length > 0 && (
        <span className="inline-flex min-h-11 flex-none items-center">
          <Carriers t={t} />
        </span>
      )}
      {screen.selection && (
        <label className="inline-flex h-11 w-11 flex-none cursor-pointer items-center justify-center">
          <input
            type="checkbox"
            checked={screen.selection.includes(t.id)}
            onChange={() => screen.toggleSelection(t.id)}
            aria-label={`Sélectionner « ${t.title} »`}
            className={`h-5 w-5 rounded border-encre/20 text-encre ${focusable}`}
          />
        </label>
      )}
      {canAssign && (
        <button
          ref={assignButton}
          type="button"
          aria-expanded={panel === "assigner"}
          onClick={() => setPanel((p) => (p === "assigner" ? null : "assigner"))}
          title="Assigner"
          className={`inline-flex h-11 flex-none items-center rounded-lg text-texte-discret transition-opacity hover:text-encre ${
            screen.grouped ? "min-w-7 justify-end" : "w-11 justify-center"
          } ${screen.grouped && t.assignees.length > 0 ? "" : "md:opacity-0 md:group-hover/ligne:opacity-100 md:focus-visible:opacity-100 md:aria-expanded:opacity-100"} ${focusable}`}
        >
          {screen.grouped && t.assignees.length > 0 ? (
            <Carriers t={t} />
          ) : (
          <svg aria-hidden="true" width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
            <circle cx="9" cy="8" r="4" />
            <path d="M2 21a7 7 0 0 1 14 0" />
            <path d="M19 8v6M16 11h6" />
          </svg>
          )}
          <span className="sr-only">Assigner « {t.title} »</span>
        </button>
      )}
      {canInsert && (
        <button
          ref={insertionTrigger}
          type="button"
          aria-expanded={insertion}
          onClick={() => setInsertion((v) => !v)}
          title="Insérer une tâche dessous"
          className={`inline-flex h-11 w-11 flex-none items-center justify-center rounded-lg text-lg font-bold text-texte-discret hover:text-encre ${focusable}`}
        >
          <span aria-hidden="true">+</span>
          <span className="sr-only">Insérer une tâche sous « {t.title} »</span>
        </button>
      )}
      {panel === "deplacer" && (
        <div className="basis-full pl-8">
          <MoveTask t={t} onClose={closePanel} />
        </div>
      )}
      {panel === "supprimer" && <DeleteTask t={t} onClose={closePanel} />}
      {panel === "assigner" && (
        <div className="basis-full pl-8">
          <AssignTask t={t} people={screen.people} hubId={screen.hubId} projectId={screen.projectId} announce={screen.announce} onClose={closePanel} />
        </div>
      )}
      {insertion && canInsert && (
        <div className="basis-full pl-8">
          <AdditionForm
            container={{ kind: "liste", id: containerId }}
            name={`sous « ${t.title} »`}
            fieldId={`insertion-${t.id}`}
            position={{ after: t.id }}
            onClose={(fresh) => {
              setInsertion(false);
              afterInsertion(() => insertionTrigger.current);
              followTask(fresh, insertionTrigger);
            }}
          />
        </div>
      )}
    </li>
  );
}

function TaskLink({ id, className, title, children, onDoubleClick }: { id: number; className: string; title?: string; children: ReactNode; onDoubleClick?: () => void }) {
  const screen = useScreen();
  return screen.inReact ? (
    <ClickDoubleLink to={screen.toTask(id)} title={title} className={className} onDoubleClick={onDoubleClick}>
      {children}
    </ClickDoubleLink>
  ) : (
    <a href={screen.toTask(id)} title={title} className={className}>
      {children}
    </a>
  );
}

// Qui porte la tâche, au bout de sa ligne.
function Carriers({ t }: { t: ProjectTask }) {
  const visible = t.assignees.slice(0, 2);
  const remainder = t.assignees.length - visible.length;
  return (
    <span role="img" aria-label={`Assignée à ${t.assignees.map((a) => a.name).join(", ")}`} className="inline-flex items-center gap-1 text-xs">
      <span className="flex -space-x-1.5">
        {visible.map((a) => (
          <Avatar key={a.id} name={a.name} size={26} />
        ))}
      </span>
      {remainder > 0 && <span className="font-bold text-texte-discret">+{remainder}</span>}
    </span>
  );
}

// Personne n'a tapé cette tâche : le workflow de l'activité l'a posée, ou une réunion l'a décidée.
function OriginLine({ origin, children }: { origin: NonNullable<ProjectTask["origin"]>; children: ReactNode }) {
  const text = origin.kind === "workflow" ? "Ajoutée par le workflow" : origin.on ? `Décidée en réunion le ${dayAndMonth(origin.on)}` : "Décidée en réunion";
  return (
    <span className="-mt-2 flex basis-full items-center gap-1.5 pb-1.5 text-[13px] leading-snug text-texte-discret">
      <Icon name={origin.kind === "workflow" ? "activity" : "contacts"} size={14} />
      {text}
      {children}
    </span>
  );
}

function Badges({ t, overdue }: { t: ProjectTask; overdue: boolean }) {
  const screen = useScreen();
  const visible = t.assignees.slice(0, 2);
  const remainder = t.assignees.length - visible.length;
  const occurrence = t.recurrence?.role === "instance" && t.recurrence.series_id ? t.recurrence : null;
  if ((screen.grouped || (!t.due_on && t.assignees.length === 0)) && !t.subtasks && !occurrence && t.comments === 0 && !t.notes) return null;
  return (
    <span className="flex flex-wrap items-center gap-1.5 text-xs">
      {occurrence && (
        // Une occurrence mène à sa série, comme le ↻ de la v1.
        <TaskLink
          id={occurrence.series_id!}
          title="Voir la série"
          className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded text-sm text-texte-discret no-underline hover:text-encre ${focusable}`}
        >
          <span aria-hidden="true">↻</span>
          <span className="sr-only">Voir la série{occurrence.label ? ` (${occurrence.label})` : ""}</span>
        </TaskLink>
      )}
      {t.comments > 0 && (
        <span className="rounded-full bg-vert-action px-1.5 font-bold leading-5 text-white">
          <span aria-hidden="true">{t.comments}</span>
          <span className="sr-only">
            {t.comments} commentaire{t.comments > 1 ? "s" : ""}
          </span>
        </span>
      )}
      {t.notes && (
        <span role="img" aria-label="A des notes" title="A des notes" className="inline-flex text-texte-discret">
          <svg aria-hidden="true" width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
            <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z" />
            <path d="M14 2v6h6" />
          </svg>
        </span>
      )}
      {!screen.grouped && t.assignees.length > 0 && (
        <span role="img" aria-label={`Assignée à ${t.assignees.map((a) => a.name).join(", ")}`} className="inline-flex items-center gap-1">
          <span className="flex -space-x-1">
            {visible.map((a) => (
              <Avatar key={a.id} name={a.name} size={22} />
            ))}
          </span>
          {remainder > 0 && <span className="font-bold text-texte-discret">+{remainder}</span>}
        </span>
      )}
      {!screen.grouped && t.due_on && (
        <span
          className={`rounded px-1.5 py-0.5 font-bold ${
            // Neutral by default; blé only for today and tomorrow, rose when late (audit design, lot 6).
            overdue ? "bg-tuile-rose text-ton-erreur" : !t.completed && gapInDays(t.due_on, screen.date) <= 1 ? "bg-tuile-ble text-ton-attention" : "bg-encre/6 text-encre-douce"
          }`}
        >
          <span className="sr-only">{overdue ? "En retard, échéance : " : "Échéance : "}</span>
          {/* Une accomplie garde sa date telle quelle (jj/mm, comme la v1), sans « il y a ». */}
          {t.completed ? jjmm(t.due_on) : dueDate(t.due_on, screen.date)}
        </span>
      )}
      {t.subtasks && (
        <span className="rounded-full bg-tuile-lavande px-2 py-0.5 tabular-nums text-encre-douce">
          <span aria-hidden="true">
            ✓ {t.subtasks.done}/{t.subtasks.total}
          </span>
          <span className="sr-only">
            {t.subtasks.done} sous-tâche{t.subtasks.done > 1 ? "s" : ""} accomplie{t.subtasks.done > 1 ? "s" : ""} sur {t.subtasks.total}
          </span>
        </span>
      )}
    </span>
  );
}

// L'ajout rapide : un titre, Entrée. Le champ reste ouvert pour une saisie en
// rafale ; Échap ou « Annuler » le referme et rend le focus au déclencheur.
export function Addition({ container, name }: { container: Container; name: string }) {
  const { grouped } = useScreen();
  const [open, setOpen] = useState(false);
  const trigger = useRef<HTMLButtonElement>(null);
  const closeAgain = useRef(false);
  const key = container.kind === "libre" ? `libres-${container.todosetId}` : String(container.id);

  useEffect(() => {
    if (!open && closeAgain.current) {
      closeAgain.current = false;
      trigger.current?.focus();
    }
  }, [open]);

  if (!open) {
    return (
      <div>
        <button
          ref={trigger}
          id={`ajout-${key}`}
          type="button"
          onClick={() => setOpen(true)}
          aria-label={`Ajouter une tâche dans ${name}`}
          className={`-ml-3 inline-flex min-h-11 items-center gap-2 rounded-lg pr-3 text-[15px] text-prune ${grouped ? "mt-1 font-bold no-underline hover:underline" : "underline"} ${focusable}`}
        >
          <span aria-hidden="true" className="flex h-11 w-11 items-center justify-center">
            <span className="h-5 w-5 rounded-md border-2 border-dashed border-encre/20" />
          </span>
          Ajouter une tâche
        </button>
      </div>
    );
  }

  return (
    <AdditionForm
      container={container}
      name={name}
      fieldId={`nouvelle-tache-${key}`}
      onClose={() => {
        closeAgain.current = true;
        setOpen(false);
      }}
    />
  );
}

// Le formulaire d'ajout : un titre, Entrée. Sans `position` (ajout en fin), le champ reste ouvert pour la
// suivante ; avec (en tête, ou sous une tâche), la tâche née referme le formulaire et `onClose` reçoit son id,
// pour que le focus la suive. Le champ prend le focus à l'ouverture.
function AdditionForm({
  container,
  name,
  fieldId,
  position,
  onClose,
}: {
  container: Container;
  name: string;
  fieldId: string;
  position?: AdditionPosition;
  onClose: (fresh?: number) => void;
}) {
  const screen = useScreen();
  const add = useAddTask(screen.projectId);
  const [title, setTitle] = useState("");
  const [error, setError] = useState(false);
  const field = useRef<HTMLInputElement>(null);

  useEffect(() => {
    field.current?.focus();
  }, []);

  const send = (e: FormEvent) => {
    e.preventDefault();
    const text = title.trim();
    if (add.isPending || !text) return;
    setError(false);
    add.mutate(
      { container: container, title: text, hubId: screen.hubId, position },
      {
        onSuccess: (r) => {
          screen.announce(`« ${text} » ajoutée.`);
          if (position) onClose(r?.recording?.id);
          else setTitle("");
        },
        onError: () => {
          setError(true);
          screen.announce(`Impossible d'ajouter « ${text} ». Réessaie.`);
          field.current?.focus();
        },
      },
    );
  };

  return (
    <form
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
      className="flex flex-col gap-1 py-1"
    >
      {/* Le libellé visible est court ; le nom accessible garde la liste visée. */}
      <label htmlFor={fieldId} className="text-sm font-bold text-encre-douce">
        Nouvelle tâche
      </label>
      <div className="flex flex-wrap items-center gap-2">
        <input
          ref={field}
          id={fieldId}
          type="text"
          value={title}
          autoComplete="off"
          maxLength={500}
          aria-label={`Nouvelle tâche dans ${name}`}
          aria-invalid={error}
          aria-describedby={error ? `${fieldId}-erreur` : undefined}
          placeholder="Une tâche à ne pas oublier…"
          onChange={(e) => setTitle(e.target.value)}
          className={`min-h-11 min-w-0 flex-1 basis-56 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focusable}`}
        />
        <button
          type="submit"
          aria-disabled={add.isPending}
          className={`${buttonClass} bg-vert-action px-4 text-white focus-visible:outline-offset-2 aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          Ajouter
        </button>
        <button type="button" onClick={() => onClose()} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          Annuler
        </button>
      </div>
      {error && (
        <p id={`${fieldId}-erreur`} className="m-0 text-sm text-alerte">
          La tâche n'a pas pu être ajoutée. Réessaie.
        </p>
      )}
    </form>
  );
}

// Un lien qu'un double clic met en édition : le simple clic attend un instant
// qu'un second ne suive pas avant d'ouvrir la page. Au clavier (Entrée), il ouvre tout de suite.
const CLICK_DOUBLE_DELAY = 250;
function ClickDoubleLink({
  to,
  className,
  title,
  children,
  onDoubleClick,
}: {
  to: string;
  className: string;
  title?: string;
  children: ReactNode;
  onDoubleClick?: () => void;
}) {
  const navigate = useNavigate();
  const timer = useRef<number | undefined>(undefined);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  return (
    <Link
      to={to}
      title={title ?? (onDoubleClick ? "Double clic pour renommer" : undefined)}
      className={className}
      onClick={(e) => {
        if (!onDoubleClick || e.detail === 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.button !== 0) return;
        e.preventDefault();
        window.clearTimeout(timer.current);
        if (e.detail > 1) return;
        timer.current = window.setTimeout(() => navigate(to), CLICK_DOUBLE_DELAY);
      }}
      onDoubleClick={(e) => {
        if (!onDoubleClick) return;
        e.preventDefault();
        window.clearTimeout(timer.current);
        onDoubleClick();
      }}
    >
      {children}
    </Link>
  );
}

// Le titre changé sur place : Entrée ou un clic ailleurs enregistre, Échap renonce.
export function EditingTitle({
  value,
  label,
  className = "",
  save,
  onClose,
}: {
  value: string;
  label: string;
  className?: string;
  save: (title: string, end: () => void) => void;
  onClose: () => void;
}) {
  const [text, setText] = useState(value);
  const [sending, setSending] = useState(false);
  const field = useRef<HTMLInputElement>(null);
  const done = useRef(false);
  useEffect(() => {
    field.current?.focus();
    field.current?.select();
  }, []);
  const validate = () => {
    if (done.current) return;
    const title = text.trim();
    done.current = true;
    if (!title || title === value) return onClose();
    setSending(true);
    save(title, onClose);
  };
  return (
    <input
      ref={field}
      type="text"
      aria-label={label}
      value={text}
      maxLength={500}
      readOnly={sending}
      onChange={(e) => setText(e.target.value)}
      onBlur={validate}
      onKeyDown={(e) => {
        if (e.key === "Enter") {
          e.preventDefault();
          validate();
        } else if (e.key === "Escape") {
          e.preventDefault();
          e.stopPropagation();
          done.current = true;
          onClose();
        }
      }}
      className={`min-h-11 w-full min-w-0 flex-1 rounded-lg border border-prune/40 bg-white px-2 text-encre shadow-sm focus:outline-2 focus:outline-prune ${className}`}
    />
  );
}

// La poignée d'une tâche : on la saisit pour glisser la ligne, on la clique pour son menu.
function TaskHandle({
  t,
  handle,
  onPointerDown,
  hasDragged,
  onEdit,
  onPanel,
}: {
  t: ProjectTask;
  handle: RefObject<HTMLButtonElement | null>;
  onPointerDown: (e: React.PointerEvent<HTMLElement>) => void;
  hasDragged: () => boolean;
  onEdit: () => void;
  onPanel: (p: "deplacer" | "supprimer" | "assigner") => void;
}) {
  const screen = useScreen();
  const [open, setOpen] = useState(false);
  const idMenu = useId();
  const archive = useArchiveTodo(screen.projectId, t.id);
  const close = (render: boolean) => {
    setOpen(false);
    if (render) window.setTimeout(() => handle.current?.focus());
  };
  const label = `Actions de la tâche ${t.title}`;
  return (
    <div className={screen.grouped ? "absolute -left-[23px] top-1 z-[1]" : "relative -ml-2 flex-none"}>
      <button
        ref={handle}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? idMenu : undefined}
        aria-label={label}
        title="Glisser pour déplacer, cliquer pour le menu"
        onPointerDown={onPointerDown}
        onClick={() => {
          if (hasDragged()) return;
          setOpen((o) => !o);
        }}
        className={`flex h-11 w-6 touch-none cursor-grab items-center justify-center rounded-md text-texte-discret transition-opacity hover:bg-survol-liste hover:text-encre active:cursor-grabbing md:opacity-0 md:group-hover/ligne:opacity-100 md:focus-visible:opacity-100 md:aria-expanded:opacity-100 ${focusable}`}
      >
        <svg aria-hidden="true" width="10" height="16" viewBox="0 0 10 16" fill="currentColor">
          <circle cx="2.5" cy="3" r="1.4" />
          <circle cx="7.5" cy="3" r="1.4" />
          <circle cx="2.5" cy="8" r="1.4" />
          <circle cx="7.5" cy="8" r="1.4" />
          <circle cx="2.5" cy="13" r="1.4" />
          <circle cx="7.5" cy="13" r="1.4" />
        </svg>
      </button>
      <ContextualMenu id={idMenu} opened={open} label={label} triggerRef={handle} onClose={close} hasLeft>
        <button
          type="button"
          role="menuitem"
          className={contextualMenuItemClass}
          onClick={() => {
            close(false);
            onEdit();
          }}
        >
          Modifier
        </button>
        <button
          type="button"
          role="menuitem"
          className={contextualMenuItemClass}
          onClick={() => {
            close(false);
            onPanel("deplacer");
          }}
        >
          Déplacer dans une autre liste
        </button>
        {screen.people.length > 0 && (
          <button
            type="button"
            role="menuitem"
            className={contextualMenuItemClass}
            onClick={() => {
              close(false);
              onPanel("assigner");
            }}
          >
            Assigner
          </button>
        )}
        <button
          type="button"
          role="menuitem"
          aria-disabled={archive.isPending || undefined}
          className={contextualMenuItemClass}
          onClick={() => {
            if (archive.isPending) return;
            close(true);
            archive.mutate(
              { hubId: screen.hubId, archiver: true },
              {
                onSuccess: () => screen.announce(`« ${t.title} » est archivée.`),
                onError: () => screen.announce(`« ${t.title} » n'a pas pu être archivée.`),
              },
            );
          }}
        >
          Archiver
        </button>
        <button
          type="button"
          role="menuitem"
          className={contextualMenuItemClass.replace("text-encre", "text-alerte")}
          onClick={() => {
            close(false);
            onPanel("supprimer");
          }}
        >
          Supprimer
        </button>
      </ContextualMenu>
    </div>
  );
}

// « Déplacer dans une autre liste » : les listes où ranger la tâche, ici et ailleurs, à chercher.
function MoveTask({ t, onClose }: { t: ProjectTask; onClose: () => void }) {
  const screen = useScreen();
  const id = useId();
  const destinations = useTodoDestinations(screen.projectId, t.id, true);
  const move = useMoveTodo(screen.projectId, t.id);
  const [choice, setChoice] = useState("");
  const [error, setError] = useState<string | null>(null);
  const groups = destinations.data?.move ?? [];
  const options = [
    { value: "", label: "Choisis une liste" },
    ...groups.flatMap((g) => g.entries.map((e) => ({ value: String(e.id), label: e.label, group: g.project.name }))),
  ];
  useEffect(() => {
    if (destinations.data) document.getElementById(`${id}-champ`)?.focus();
  }, [destinations.data, id]);
  const send = (e: FormEvent) => {
    e.preventDefault();
    if (move.isPending) return;
    if (!choice) return setError("Choisis une liste.");
    const name = options.find((o) => o.value === choice)?.label ?? "";
    setError(null);
    move.mutate(
      { hubId: screen.hubId, destinationId: Number(choice) },
      {
        onSuccess: () => {
          screen.announce(`« ${t.title} » déplacée dans ${name}.`);
          onClose();
        },
        onError: () => setError("La tâche n'a pas pu être déplacée."),
      },
    );
  };
  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape" && !e.defaultPrevented) {
          e.preventDefault();
          onClose();
        }
      }}
      aria-label={`Déplacer « ${t.title} » dans une autre liste`}
      className="my-2 flex flex-col gap-3 rounded-xl border border-encre/10 bg-canevas/60 p-3"
    >
      {destinations.isPending ? (
        <p role="status" className="m-0 text-texte-discret">
          Chargement des listes…
        </p>
      ) : destinations.isError ? (
        <p role="alert" className="m-0 font-bold text-alerte">
          Les listes n'ont pas pu être chargées.
        </p>
      ) : groups.length === 0 ? (
        <p className="m-0 text-encre-douce">Aucune autre liste où la déplacer.</p>
      ) : (
        <SearchableList
          label="Déplacer dans"
          visibleLabel="text-sm font-bold text-encre"
          options={options}
          value={choice}
          onChoose={(v) => {
            setChoice(v);
            setError(null);
          }}
          inputId={`${id}-champ`}
          invalid={error ? true : undefined}
          describedBy={error ? `${id}-erreur` : undefined}
          className="sm:max-w-md"
          compact
        />
      )}
      {error && (
        <p id={`${id}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        {groups.length > 0 && (
          <button
            type="submit"
            aria-disabled={move.isPending || undefined}
            className={`${buttonClass} bg-vert-action text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}
          >
            {move.isPending ? "Déplacement…" : "Déplacer"}
          </button>
        )}
        <button type="button" onClick={onClose} className={`${buttonClass} border border-encre/14 bg-white text-encre`}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// « Supprimer » : la tâche part à la corbeille, après confirmation.
function DeleteTask({ t, onClose }: { t: ProjectTask; onClose: () => void }) {
  const screen = useScreen();
  const remove = useTrashTodo(screen.projectId);
  return (
    <div className="basis-full pl-8">
      <ConfirmationOnline
        text={`Supprimer la tâche « ${t.title} » ?`}
        label="Supprimer"
        namedByQuestion
        danger
        sending={remove.isPending}
        onConfirm={() => {
          if (remove.isPending) return;
          remove.mutate(
            { hubId: screen.hubId, id: t.id },
            {
              onSuccess: () => screen.announce(`« ${t.title} » est supprimée.`),
              onError: () => {
                screen.announce(`« ${t.title} » n'a pas pu être supprimée.`);
                onClose();
              },
            },
          );
        }}
        onCancel={onClose}
      />
    </div>
  );
}
