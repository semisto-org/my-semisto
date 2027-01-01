import { useEffect, useMemo, useRef, useState, type KeyboardEvent, type PointerEvent, type ReactNode } from "react";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { useMe } from "../../api/me";
import { moveInOrder, useOrderLists, useRetainFinishedLists, useProjectTasks, type TaskList, type ProjectTask, type TodosetProject } from "../../api/projectTodoset";
import { useProjectTodolist } from "../../api/projectTodolist";
import { useActivityCards, type ActivityCard } from "../../api/academySessionTasks";
import { dayAndMonth, dayNumber, gapInDays, dueDate, range, shortMonth } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Button } from "../../ui/Button";
import { Icon } from "../../ui/Icon";
import { Modal } from "../../ui/Modal";
import { PageHeader } from "../../ui/PageHeader";
import { EmptyState } from "../../ui/Feedback";
import { focus } from "./editing";
import { ToolActions } from "./Tasks";
import { TodoDetail } from "./TodoDetail";
import { TodolistPage } from "./TodolistPage";
import { TasksTabs } from "./TasksTabs";
import { COLLECTIVE } from "./taskBucket";
import { ListForm } from "./ListForm";
import { doneOutOf, stepsOf, toGroups } from "./miniProject";

// La section « Tâches » du collectif (Michael, 2026-12-16) : une carte par liste,
// en deux familles (2027-01-01). Un mini-projet montre son objectif, ses étapes, sa
// prochaine tâche, qui en répond et sa fin ; une liste « En continu » tient en deux
// lignes : sa prochaine tâche et ce qui reste à faire. Cliquer ouvre la liste dans
// une modale ; cliquer une tâche la montre dans la même modale, avec le retour à
// sa liste et la tâche voisine. L'adresse suit (/tasks/todolists/:id,
// /tasks/todos/:id) : un lien partagé rouvre la même modale sur les cartes.
// En tête, les activités Academy (Michael, 2027-01-01) : chacune a une seule liste,
// la même que sur sa page, où sa carte mène.
// L'ordre des cartes est celui des listes ; tout membre le change en glissant une
// carte (ou au clavier, flèches sur sa poignée). Une liste neuve arrive à la fin.

const SECTION = "/tasks";

type Filter = "toutes" | "moi" | "echeance";

export function TaskSection() {
  const { todolistId, todoId } = useParams();
  const query = useProjectTasks(COLLECTIVE);
  const data = query.data;
  const title = useRef<HTMLHeadingElement>(null);
  const navigate = useNavigate();
  const close = () => navigate(SECTION);
  const todoset = data?.todoset ?? null;
  const booked = query.error instanceof ApiError && query.error.status === 403;

  return (
    <div className="flex max-w-page flex-col gap-5 pb-10">
      {booked ? (
        <>
          <PageHeader title="Tâches" titleRef={title} />
          <TasksTabs />
          <p className="m-0 text-encre-douce">Les tâches du collectif sont réservées à ses membres actifs.</p>
        </>
      ) : query.isPending ? (
        <>
          <PageHeader title="Tâches" titleRef={title} />
          <p role="status" className="m-0 text-texte-discret">
            Chargement des tâches…
          </p>
        </>
      ) : query.isError || !data || !todoset ? (
        <>
          <PageHeader title="Tâches" titleRef={title} />
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger les tâches.</p>
            <Button variant="primary" onClick={() => void query.refetch()}>
              Réessayer
            </Button>
          </div>
        </>
      ) : (
        <Cards todoset={todoset} date={data.date} hubId={data.project.hub_id} singleReading={data.project.read_only} title={title} />
      )}

      {todolistId && <ListModal key="liste" id={Number(todolistId)} todoset={todoset} onClose={close} />}
      {todoId && (
        <Modal key="tache" onClose={close} bar={<TaskBar todoId={Number(todoId)} todoset={todoset} onClose={close} />}>
          <TodoDetail inModal />
        </Modal>
      )}
    </div>
  );
}

// A mini-project puts its steps and its discussion side by side: a wider window.
function ListModal({ id, todoset, onClose }: { id: number; todoset: TodosetProject | null; onClose: () => void }) {
  const page = useProjectTodolist(COLLECTIVE, String(id)).data;
  const mini = (page?.list ?? todoset?.lists.find((l) => l.id === id))?.mini_project ?? false;
  // The window widens as soon as the card says so, the page spreads to its edges once it is there.
  return (
    <Modal onClose={onClose} bar={<ListBar onClose={onClose} />} wide={mini} flush={page?.list.mini_project ?? false}>
      <TodolistPage inModal />
    </Modal>
  );
}

// ── Les cartes ───────────────────────────────────────────────────────────────

const openOf = (l: TaskList): ProjectTask[] => [...l.tasks, ...l.groups.flatMap((g) => g.tasks)];

// La prochaine tâche d'une liste : la plus proche de son échéance (le retard d'abord,
// c'est le plus proche), sinon la première de la liste.
export function nextOf(tasks: ProjectTask[]): ProjectTask | undefined {
  const dated = tasks.filter((t) => t.due_on).sort((a, b) => (a.due_on! < b.due_on! ? -1 : a.due_on! > b.due_on! ? 1 : 0));
  return dated[0] ?? tasks[0];
}

const overdueIn = (l: TaskList, date: string) => openOf(l).filter((t) => t.due_on && gapInDays(t.due_on, date) < 0).length;

function Cards({
  todoset,
  date,
  hubId,
  singleReading,
  title,
}: {
  todoset: TodosetProject;
  date: string;
  hubId: number;
  singleReading: boolean;
  title: React.RefObject<HTMLHeadingElement | null>;
}) {
  const me = useMe().data?.id;
  const navigate = useNavigate();
  const [filter, setFilter] = useState<Filter>("toutes");
  const [announcement, setAnnouncement] = useState("");
  const timer = useRef<number | undefined>(undefined);
  const announce = (t: string) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  };
  useEffect(() => () => window.clearTimeout(timer.current), []);

  // L'ordre montré : celui du serveur, ou celui qu'on vient de glisser en attendant sa relecture.
  const [ordering, setOrder] = useState<number[] | null>(null);
  useEffect(() => setOrder(null), [todoset]);
  const order = useOrderLists(COLLECTIVE);
  const all = ordering ?? todoset.lists.map((l) => l.id);
  const byId = useMemo(() => new Map(todoset.lists.map((l) => [l.id, l])), [todoset.lists]);
  const lists = all.map((id) => byId.get(id)).filter((l): l is TaskList => !!l);

  // Les listes entièrement faites se replient ; le choix est retenu par personne (v1 #792).
  const [finished, setFinished] = useState(todoset.shown_finished_lists);
  const retain = useRetainFinishedLists(COLLECTIVE);
  const nbFinished = lists.filter((l) => l.finished).length;
  const toggleFinished = () => {
    const wanted = !finished;
    setFinished(wanted);
    retain.mutate({ shown: wanted, hubId });
  };

  const keep = (l: TaskList) => {
    if (l.finished && !finished) return false;
    if (filter === "moi") return (l.mini_project && l.responsible?.id === me) || openOf(l).some((t) => t.assignees.some((a) => a.id === me));
    if (filter === "echeance") return (l.mini_project && !!l.ends_on) || openOf(l).some((t) => t.due_on);
    return true;
  };
  const visible = lists.filter(keep);
  const minis = visible.filter((l) => l.mini_project);
  const ongoing = visible.filter((l) => !l.mini_project);
  const draggable = filter === "toutes" && !singleReading;

  const save = (fresh: number[], says: string) => {
    setOrder(fresh);
    order.mutate(
      { todosetId: todoset.id, ids: fresh, hubId },
      {
        onSuccess: () => announce(says),
        onError: () => {
          setOrder(null);
          announce("Le nouvel ordre n'a pas pu être enregistré. Réessaie.");
        },
      },
    );
  };

  const release = (ids: number[], id: number) => {
    // L'ordre complet : les listes cachées (terminées repliées) gardent leur place relative.
    const remaining = all.filter((x) => !ids.includes(x));
    const full = [...ids];
    all.forEach((x, i) => {
      if (remaining.includes(x)) full.splice(Math.min(i, full.length), 0, x);
    });
    if (full.join() === all.join()) return;
    const l = byId.get(id);
    save(full, `« ${l?.title ?? "La liste"} » est en position ${ids.indexOf(id) + 1} sur ${ids.length}.`);
  };
  const dragMinis = useDragCards(minis.map((l) => l.id), release);
  const dragOngoing = useDragCards(ongoing.map((l) => l.id), release);

  const toKeyboard = (e: KeyboardEvent<HTMLButtonElement>, l: TaskList) => {
    const to = e.key === "ArrowLeft" || e.key === "ArrowUp" ? "haut" : e.key === "ArrowRight" || e.key === "ArrowDown" ? "bas" : null;
    if (!to) return;
    e.preventDefault();
    const ids = (l.mini_project ? minis : ongoing).map((x) => x.id);
    const fresh = moveInOrder(all, ids, l.id, to);
    if (!fresh) return;
    const rank = ids.indexOf(l.id) + (to === "haut" ? 0 : 2);
    save(fresh, `« ${l.title} » est en position ${rank} sur ${ids.length}.`);
    requestAnimationFrame(() => document.getElementById(`poignee-liste-${l.id}`)?.focus());
  };

  const open = lists.filter((l) => !l.finished).flatMap(openOf);
  const activities = useActivityCards().data ?? [];
  const nbLists = lists.filter((l) => !l.finished).length + activities.length;
  const nbOpen = open.length + activities.reduce((n, a) => n + a.open, 0);
  const overdue = open.filter((t) => t.due_on && gapInDays(t.due_on, date) < 0).length + activities.reduce((n, a) => n + a.overdue, 0);
  const shownActivities = activities.filter((a) => (filter === "moi" ? a.mine : filter === "echeance" ? a.dated : true));
  const free = todoset.free.tasks;
  // La fenêtre « Nouvelle liste », et la sorte qu'elle propose d'abord.
  const [creation, setCreation] = useState<"ongoing" | "mini" | null>(null);
  const canCreate = !singleReading && filter === "toutes";

  return (
    <>
      <PageHeader
        title="Tâches"
        titleRef={title}
        actions={
          <>
            <ToolActions todoset={todoset} hubId={hubId} projectId={COLLECTIVE} singleReading={singleReading} announce={announce} />
            {!singleReading && (
              <Button variant="create" onClick={() => setCreation("ongoing")}>
                Nouvelle liste
              </Button>
            )}
          </>
        }
      />

      <TasksTabs />

      {todoset.lists.length === 0 && activities.length === 0 ? (
        <EmptyState title="Pas encore de liste" sentence="Une liste rassemble les tâches d'un même sujet. Crée la première." action={singleReading ? undefined : { label: "Nouvelle liste", onClick: () => setCreation("ongoing") }} />
      ) : (
        <>
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="m-0 flex flex-wrap gap-x-4 gap-y-1 text-secondaire text-texte-discret" data-help="tasks-summary">
              <span>
                <b className="text-encre">{nbLists}</b> liste{nbLists > 1 ? "s" : ""}
              </span>
              <span>
                <b className="text-encre">{nbOpen}</b> tâche{nbOpen > 1 ? "s" : ""} à faire
              </span>
              {overdue > 0 && (
                <span className="font-bold text-ton-erreur">
                  {overdue} en retard
                </span>
              )}
            </p>
            <div role="group" aria-label="Montrer" data-help="tasks-filters" className="flex rounded-full bg-white p-[3px] ring-1 ring-inset ring-encre/10">
              {(
                [
                  ["toutes", "Toutes"],
                  ["moi", "Les miennes"],
                  ["echeance", "Avec échéance"],
                ] as const
              ).map(([id, label]) => (
                <button
                  key={id}
                  type="button"
                  aria-pressed={filter === id}
                  onClick={() => setFilter(id)}
                  className={`min-h-9 rounded-full px-3 text-secondaire font-bold sm:px-3.5 ${focus} ${filter === id ? "bg-encre text-white" : "text-encre-douce hover:text-encre"}`}
                >
                  {label}
                </button>
              ))}
            </div>
          </div>

          {shownActivities.length > 0 && <Activities activities={shownActivities} date={date} />}

          {(minis.length > 0 || canCreate) && (
            <section aria-labelledby="mini-projets" className="flex flex-col gap-5 max-sm:gap-4" data-testid="mini-projects">
              <GroupTitle id="mini-projets" title="Mini-projets" hint="Un objectif, une personne responsable, une fin." />
              <ul role="list" className={grid} {...dragMinis.zone}>
                {minis.map((l) => (
                    <MiniProjectCard
                      key={l.id}
                      list={l}
                      date={date}
                      handle={draggable && minis.length > 1 ? <Handle list={l} onPointerDown={dragMinis.enter(l.id)} onKeyDown={(e) => toKeyboard(e, l)} /> : undefined}
                      inProgress={dragMinis.inProgress === l.id}
                    />
                ))}
                {canCreate && (
                  <li className="order-last list-none">
                    <NewCard label="Nouveau mini-projet" hint="Par exemple un événement ou un chantier" onClick={() => setCreation("mini")} className="min-h-[120px] sm:min-h-[200px]" />
                  </li>
                )}
              </ul>
            </section>
          )}

          {(ongoing.length > 0 || canCreate) && (
            <section aria-labelledby="en-continu" className="flex flex-col gap-5 max-sm:gap-4" data-testid="ongoing-lists">
              <GroupTitle id="en-continu" title="En continu" hint="Le travail courant, sans date de fin." />
              {/* Sur téléphone, une seule carte blanche et une ligne par liste. */}
              <ul
                role="list"
                className="m-0 grid list-none grid-cols-1 p-0 max-sm:rounded-carte max-sm:bg-white max-sm:px-[18px] max-sm:py-1.5 max-sm:shadow-carte-douce sm:grid-cols-2 sm:gap-3.5 xl:grid-cols-3"
                {...dragOngoing.zone}
              >
                {ongoing.map((l) => (
                    <OngoingCard
                      key={l.id}
                      list={l}
                      date={date}
                      handle={draggable && ongoing.length > 1 ? <Handle list={l} onPointerDown={dragOngoing.enter(l.id)} onKeyDown={(e) => toKeyboard(e, l)} compact /> : undefined}
                      inProgress={dragOngoing.inProgress === l.id}
                    />
                ))}
                {canCreate && (
                  <li className="order-last list-none max-sm:border-t max-sm:border-encre/10 max-sm:first:border-t-0" data-help="tasks-new-list">
                    <button
                      type="button"
                      onClick={() => setCreation("ongoing")}
                      className={`flex min-h-14 w-full items-center gap-2 text-courant font-bold text-prune sm:h-full sm:min-h-[72px] sm:justify-center sm:rounded-[18px] sm:border-2 sm:border-dashed sm:border-encre/20 sm:hover:bg-white/60 ${focus}`}
                    >
                      <Icon name="add" size={18} />
                      Nouvelle liste
                    </button>
                  </li>
                )}
              </ul>
            </section>
          )}

          {visible.length === 0 && shownActivities.length === 0 && filter !== "toutes" && (
            <p className="m-0 text-encre-douce">{filter === "moi" ? "Aucune liste ne t'assigne une tâche à faire." : "Aucune liste n'a de tâche avec échéance."}</p>
          )}

          {nbFinished > 0 && (
            <button type="button" onClick={toggleFinished} className={`self-start rounded-full px-2 py-2 text-secondaire font-bold text-texte-discret hover:text-encre ${focus}`}>
              {finished ? "Replier les listes terminées" : nbFinished > 1 ? `Afficher les ${nbFinished} listes terminées` : "Afficher la liste terminée"}
            </button>
          )}

          {free.length > 0 && (
            <section aria-labelledby="taches-sans-liste" className="rounded-carte bg-white px-[22px] py-5 shadow-carte-douce">
              <h2 id="taches-sans-liste" className="m-0 mb-2 text-h3-carte font-black text-encre">
                Sans liste
              </h2>
              <ul className="m-0 flex list-none flex-col p-0">
                {free.map((t) => (
                  <li key={t.id}>
                    <Link to={`${SECTION}/todos/${t.id}`} className={`flex min-h-11 items-center rounded-ligne px-2 text-corps text-encre no-underline hover:bg-survol-liste ${focus}`}>
                      {t.title}
                    </Link>
                  </li>
                ))}
              </ul>
            </section>
          )}
        </>
      )}
      <p role="status" className="sr-only">
        {announcement}
      </p>
      {creation && (
        <Modal onClose={() => setCreation(null)} bar={<CreationBar onClose={() => setCreation(null)} />}>
          <div className="pb-6 pt-1 sm:pb-8">
            <ListForm
              mode="create"
              mini={creation === "mini"}
              hubId={hubId}
              onCancel={() => setCreation(null)}
              onDone={(id) => {
                setCreation(null);
                navigate(`${SECTION}/todolists/${id}`);
              }}
            />
          </div>
        </Modal>
      )}
    </>
  );
}

const grid = "m-0 grid list-none grid-cols-1 gap-3 p-0 sm:grid-cols-2 sm:gap-4 xl:grid-cols-3 xl:gap-5";

function GroupTitle({ id, title, hint, children }: { id: string; title: string; hint: string; children?: ReactNode }) {
  return (
    <div className="-mb-1 mt-2 flex items-end justify-between gap-4">
      <div className="min-w-0">
        <h2 id={id} className="m-0 text-2xl font-extrabold text-encre">
          {title}
        </h2>
        <p className="m-0 mt-0.5 text-courant text-texte-discret">{hint}</p>
      </div>
      {children}
    </div>
  );
}

// ── Les activités Academy ────────────────────────────────────────────────────

const AHEAD = 3;

function Activities({ activities, date }: { activities: ActivityCard[]; date: string }) {
  const [all, setAll] = useState(false);
  const shown = all ? activities : activities.slice(0, AHEAD);
  return (
    <section aria-labelledby="activites-academy" className="flex flex-col gap-5" data-testid="academy-activities">
      <GroupTitle id="activites-academy" title="Activités Academy" hint="La liste se crée toute seule avec l'activité.">
        {activities.length > AHEAD && (
          <button type="button" aria-expanded={all} onClick={() => setAll(!all)} className={`inline-flex min-h-11 shrink-0 items-end rounded text-courant font-bold text-prune underline sm:min-h-0 ${focus}`}>
            {all ? "Voir moins" : <>Voir les {activities.length}<span className="max-sm:sr-only">&nbsp;activités</span></>}
          </button>
        )}
      </GroupTitle>
      <ul role="list" className={grid}>
        {shown.map((a) => (
          <ActivityCardItem key={a.id} a={a} date={date} />
        ))}
      </ul>
    </section>
  );
}

// « 13 février au 13 mars », « 13 et 14 mars », « 20 mars ».
export function activityDates(from: string | null, until: string | null): string {
  if (!from) return "Date à fixer";
  if (!until || until === from) return dayAndMonth(from);
  if (gapInDays(until, from) === 1 && from.slice(0, 7) === until.slice(0, 7)) return `${dayNumber(from)} et ${dayAndMonth(until)}`;
  return range(from, until).replace(/ \d{4}/g, "");
}

function ActivityCardItem({ a, date }: { a: ActivityCard; date: string }) {
  const total = a.open + a.done;
  const titleId = `carte-activite-${a.id}`;
  const next = a.preview.find((t) => t.due_on && gapInDays(t.due_on, date) >= 0);
  return (
    <li className="relative list-none rounded-carte bg-white shadow-carte-douce transition-[box-shadow,transform] hover:-translate-y-0.5 hover:shadow-card-hover focus-within:shadow-card-hover">
      <Link to={`/academy/sessions/${a.id}/tasks`} aria-labelledby={titleId} className={`flex h-full flex-col gap-3 rounded-carte px-[22px] pb-[18px] pt-5 text-encre no-underline ${focus}`}>
        <span className="flex items-start gap-3">
          <span aria-hidden="true" className="flex h-[45px] w-[50px] shrink-0 flex-col items-center justify-center rounded-xl bg-tuile-rose leading-none text-ton-erreur">
            {a.from ? (
              <>
                <span className="text-lg font-black leading-none tabular-nums">{dayNumber(a.from)}</span>
                <span className="mt-0.5 text-xs font-bold leading-none">{shortMonth(a.from)}</span>
              </>
            ) : (
              <span className="text-lg font-black">?</span>
            )}
          </span>
          <span className="min-w-0">
            <h3 id={titleId} className="m-0 line-clamp-2 text-h3-carte font-black leading-[1.2] [overflow-wrap:anywhere]">
              {a.name}
            </h3>
            <span className="mt-0.5 block text-secondaire text-texte-discret">{activityDates(a.from, a.until)}</span>
          </span>
        </span>
        <Progress done={a.done} total={total} open={a.open} />
        <Preview tasks={a.preview} remainder={a.open - a.preview.length} date={date} empty={total === 0} />
        {(a.overdue > 0 || next || a.people.length > 0) && (
          <span className="flex min-h-7 items-center justify-between gap-2">
            <span className="flex flex-wrap gap-1.5">
              <DueChip overdue={a.overdue} next={next?.due_on ?? null} date={date} />
            </span>
            <People people={a.people} />
          </span>
        )}
      </Link>
    </li>
  );
}

function Progress({ done, total, open }: { done: number; total: number; open: number }) {
  return (
    <span className="block">
      <span className="block h-1.5 overflow-hidden rounded-full bg-terre" aria-hidden="true">
        <span className="block h-full rounded-full bg-vert-action" style={{ width: `${total ? Math.round((done / total) * 100) : 0}%` }} />
      </span>
      <span className="mt-1.5 flex justify-between text-xs text-texte-discret">
        <span>{total === 0 ? "Liste vide" : open === 0 ? "Tout est fait" : done ? `${done} faite${done > 1 ? "s" : ""} sur ${total}` : "Rien de coché pour l'instant"}</span>
        {open > 0 && <b className="text-encre">{open} à faire</b>}
      </span>
    </span>
  );
}

function Preview({ tasks, remainder, date, empty }: { tasks: { id: number; title: string; due_on: string | null }[]; remainder: number; date: string; empty: boolean }) {
  return (
    <span className="flex flex-1 flex-col gap-1.5">
      {tasks.map((t) => {
        const overdue = !!t.due_on && gapInDays(t.due_on, date) < 0;
        return (
          <span key={t.id} className="flex items-center gap-2 text-[13.5px] text-encre-douce">
            <span aria-hidden="true" className="size-[13px] shrink-0 rounded-[4px] ring-[1.5px] ring-inset ring-prune/40" />
            <span className="line-clamp-1 min-w-0 flex-1">{t.title}</span>
            {t.due_on && (
              <span className={`shrink-0 text-[11.5px] font-bold ${overdue ? "text-ton-erreur" : "text-ton-attention"}`}>
                <span className="sr-only">{overdue ? "En retard, échéance : " : "Échéance : "}</span>
                {dueDate(t.due_on, date)}
              </span>
            )}
          </span>
        );
      })}
      {remainder > 0 && (
        <span className="pl-[21px] text-[12.5px] text-texte-discret">
          + {remainder} autre{remainder > 1 ? "s" : ""}
        </span>
      )}
      {empty && <span className="text-[13.5px] italic text-texte-discret">Aucune tâche pour l'instant</span>}
    </span>
  );
}

function DueChip({ overdue, next, date }: { overdue: number; next: string | null; date: string }) {
  if (overdue > 0) return <span className="inline-flex h-6 items-center rounded-full bg-tuile-rose px-2.5 text-pastille font-bold text-ton-erreur">{overdue} en retard</span>;
  if (next) return <span className="inline-flex h-6 items-center rounded-full bg-tuile-ble px-2.5 text-pastille font-bold text-ton-attention">Échéance {dueDate(next, date)}</span>;
  return null;
}

function People({ people }: { people: { id: number; name: string }[] }) {
  if (people.length === 0) return null;
  const visible = people.slice(0, 4);
  return (
    <span role="img" aria-label={`Tâches assignées à ${people.map((p) => p.name).join(", ")}`} className="flex items-center">
      <span className="flex -space-x-1.5">
        {visible.map((p) => (
          <Avatar key={p.id} name={p.name} size={28} />
        ))}
      </span>
      {people.length > visible.length && <span className="ml-1 text-xs font-bold text-texte-discret">+{people.length - visible.length}</span>}
    </span>
  );
}

// ── Un mini-projet ───────────────────────────────────────────────────────────

const BAR = { done: "bg-vert-action", current: "bg-vert-action/40", next: "bg-terre" };

function MiniProjectCard({ list, date, handle, inProgress }: { list: TaskList; date: string; handle?: ReactNode; inProgress: boolean }) {
  const titleId = `carte-liste-${list.id}`;
  const open = openOf(list);
  const done = list.completed.length;
  const steps = stepsOf(list);
  const at = steps.findIndex((s) => s.state === "current");
  // Dans l'étape en cours d'abord : c'est là qu'on en est.
  const next = (at >= 0 && nextOf(steps[at]!.tasks)) || nextOf(open);
  const overdue = overdueIn(list, date);
  const where = list.finished
    ? "Tout est fait"
    : steps.length > 0
      ? at >= 0
        ? `Étape ${at + 1} sur ${steps.length} : ${steps[at]!.title}`
        : "Toutes les étapes sont faites"
      : open.length + done === 0
        ? "Aucune tâche pour l'instant"
        : doneOutOf(done, open.length + done);
  return (
    <li
      data-card-list={list.id}
      className={`group relative list-none rounded-carte bg-white shadow-carte-douce transition-[box-shadow,transform,opacity] hover:-translate-y-0.5 hover:shadow-card-hover focus-within:shadow-card-hover ${inProgress ? "z-10 scale-[1.02] opacity-80 shadow-card-hover" : ""}`}
    >
      <Link to={`${SECTION}/todolists/${list.id}`} aria-labelledby={titleId} className={`flex h-full flex-col gap-3 rounded-carte px-[22px] py-5 text-encre no-underline ${focus}`}>
        <span className="flex items-start gap-1.5">
          <h3 id={titleId} className="m-0 line-clamp-2 text-lg font-black leading-tight [overflow-wrap:anywhere]">
            {list.title}
          </h3>
          <Lock list={list} className="mt-[3px]" />
        </span>
        {list.objective && <span className="line-clamp-2 text-courant leading-snug text-encre-douce">{list.objective}</span>}
        <span className="flex flex-col gap-[7px]">
          {steps.length > 0 ? (
            <span aria-hidden="true" className="flex gap-[5px]">
              {steps.map((s) => (
                <span key={s.id} className={`h-1.5 flex-1 rounded-full ${BAR[s.state]}`} />
              ))}
            </span>
          ) : (
            <span aria-hidden="true" className="block h-1.5 overflow-hidden rounded-full bg-terre">
              <span className="block h-full rounded-full bg-vert-action" style={{ width: `${open.length + done ? Math.round((done / (open.length + done)) * 100) : 0}%` }} />
            </span>
          )}
          <span className="flex items-baseline justify-between gap-2 text-[13.5px] font-bold text-encre-douce">
            <span className="min-w-0 truncate">{where}</span>
            {overdue > 0 && <span className="shrink-0 text-ton-erreur">{overdue} en retard</span>}
          </span>
        </span>
        {next && <TaskLine t={next} date={date} />}
        <span className="mt-auto flex min-h-7 items-center justify-between gap-3 text-[13.5px]">
          {list.responsible ? (
            <span className="flex min-w-0 items-center gap-2">
              <Avatar name={list.responsible.name} size={28} />
              <span className="sr-only">Responsable : </span>
              <span className="truncate text-sm font-bold text-encre-douce">{list.responsible.name}</span>
            </span>
          ) : (
            <span className="text-texte-discret">Sans responsable</span>
          )}
          {list.ends_on && <span className={`shrink-0 ${!list.finished && gapInDays(list.ends_on, date) < 0 ? "font-bold text-ton-erreur" : "text-texte-discret"}`}>{endLabel(list.ends_on, date)}</span>}
        </span>
      </Link>
      {handle}
    </li>
  );
}

// « Fin le 30 juin », avec l'année quand ce n'est pas celle-ci.
const endLabel = (iso: string, date: string) => `Fin le ${dayAndMonth(iso)}${iso.slice(0, 4) === date.slice(0, 4) ? "" : ` ${iso.slice(0, 4)}`}`;

function TaskLine({ t, date }: { t: ProjectTask; date: string }) {
  const overdue = !!t.due_on && gapInDays(t.due_on, date) < 0;
  return (
    <span className="flex items-center gap-2.5 text-courant text-encre-douce">
      <span aria-hidden="true" className="size-[18px] shrink-0 rounded-[5px] border-2 border-filet-champ bg-white" />
      <span className="min-w-0 flex-1 truncate">
        <span className="sr-only">Prochaine tâche : </span>
        {t.title}
      </span>
      {t.due_on && (
        <span className={`shrink-0 text-[13px] font-bold ${overdue ? "text-ton-erreur" : "text-ton-attention"}`}>
          <span className="sr-only">{overdue ? "En retard, échéance : " : "Échéance : "}</span>
          {dueDate(t.due_on, date)}
        </span>
      )}
    </span>
  );
}

function Lock({ list, className = "" }: { list: TaskList; className?: string }) {
  if (!list.access_groups?.length) return null;
  const label = `Réservé ${toGroups(list.access_groups)}`;
  return (
    <span role="img" aria-label={label} title={label} className={`inline-flex shrink-0 text-texte-discret ${className}`}>
      <Icon name="cadenas" size={15} />
    </span>
  );
}

// ── Une liste « En continu » ─────────────────────────────────────────────────

function OngoingCard({ list, date, handle, inProgress }: { list: TaskList; date: string; handle?: ReactNode; inProgress: boolean }) {
  const titleId = `carte-liste-${list.id}`;
  const open = openOf(list);
  const overdue = overdueIn(list, date);
  const next = nextOf(open);
  return (
    <li
      data-card-list={list.id}
      className={`group relative list-none transition-[box-shadow,transform,opacity] max-sm:border-t max-sm:border-encre/10 max-sm:first:border-t-0 sm:rounded-[18px] sm:bg-white sm:shadow-carte-douce sm:hover:-translate-y-0.5 sm:hover:shadow-card-hover sm:focus-within:shadow-card-hover ${inProgress ? "z-10 scale-[1.02] opacity-80 shadow-card-hover" : ""}`}
    >
      <Link to={`${SECTION}/todolists/${list.id}`} aria-labelledby={titleId} className={`flex h-full items-center gap-3 py-[13px] text-encre no-underline sm:gap-3.5 sm:rounded-[18px] sm:px-[18px] sm:py-[15px] ${focus}`}>
        <span className="flex min-w-0 flex-1 flex-col gap-0.5 sm:gap-1">
          <span className="flex items-center gap-1.5">
            <h3 id={titleId} className="m-0 min-w-0 text-base font-black leading-tight [overflow-wrap:anywhere] sm:truncate">
              {list.title}
            </h3>
            <Lock list={list} />
          </span>
          <span className="truncate text-[13.5px] leading-snug text-texte-discret">
            {overdue > 0 && <span className="font-bold text-ton-erreur">{overdue} en retard · </span>}
            {list.access_groups?.length ? (
              `Réservé ${toGroups(list.access_groups)}`
            ) : next ? (
              <>
                <span className="max-sm:sr-only">Ensuite : </span>
                {next.title}
              </>
            ) : list.finished ? (
              "Tout est fait"
            ) : (
              "Aucune tâche pour l'instant"
            )}
          </span>
        </span>
        <span className="shrink-0 text-[19px] font-black leading-none tabular-nums sm:text-[22px]" aria-label={`${open.length} à faire`}>
          {open.length}
        </span>
        <span aria-hidden="true" className="inline-flex text-texte-discret sm:hidden">
          <Icon name="chevronRight" size={16} />
        </span>
      </Link>
      {handle}
    </li>
  );
}

function NewCard({ label, hint, onClick, className }: { label: string; hint: string; onClick: () => void; className: string }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`flex h-full w-full flex-col items-center justify-center gap-2 rounded-carte border-2 border-dashed border-encre/20 bg-transparent p-[18px] text-courant font-bold text-prune hover:bg-white/60 ${className} ${focus}`}
    >
      <Icon name="add" size={24} />
      {label}
      <span className="max-w-[230px] text-[13.5px] font-normal leading-snug text-texte-discret">{hint}</span>
    </button>
  );
}

// La poignée d'une carte : glisser, ou les flèches du clavier. Une ligne de téléphone n'en a pas (`compact`).
function Handle({ list, onPointerDown, onKeyDown, compact = false }: { list: TaskList; onPointerDown: (e: PointerEvent<HTMLButtonElement>) => void; onKeyDown: (e: KeyboardEvent<HTMLButtonElement>) => void; compact?: boolean }) {
  return (
    <button
      type="button"
      id={`poignee-liste-${list.id}`}
      aria-label={`Déplacer la liste « ${list.title} »`}
      title="Glisser pour déplacer la liste (ou flèches du clavier)"
      onPointerDown={onPointerDown}
      onKeyDown={onKeyDown}
      className={`absolute left-1/2 flex w-11 -translate-x-1/2 cursor-grab touch-none items-center justify-center rounded-full text-prune/50 hover:text-prune focus-visible:opacity-100 active:cursor-grabbing sm:opacity-0 sm:group-hover:opacity-100 ${compact ? "top-0 h-4 max-sm:hidden" : "top-0.5 h-6"} ${focus}`}
    >
      <svg aria-hidden="true" width="22" height="10" viewBox="0 0 22 10" fill="currentColor">
        <circle cx="5" cy="3" r="1.4" />
        <circle cx="11" cy="3" r="1.4" />
        <circle cx="17" cy="3" r="1.4" />
        <circle cx="5" cy="7" r="1.4" />
        <circle cx="11" cy="7" r="1.4" />
        <circle cx="17" cy="7" r="1.4" />
      </svg>
    </button>
  );
}

// Le glisser d'une carte : on saisit sa poignée, la carte suit l'ordre de la
// grille sous le pointeur (avant ou après la carte survolée), et on lâche pour
// enregistrer. Rien ne part tant que l'ordre n'a pas changé.
function useDragCards(ids: number[], release: (ordering: number[], id: number) => void) {
  const [inProgress, setInProgress] = useState<number | null>(null);
  const [preview, setPreview] = useState<number[] | null>(null);
  const state = useRef<{ id: number; order: number[] } | null>(null);

  const enter = (id: number) => (e: PointerEvent<HTMLButtonElement>) => {
    if (e.button !== 0) return;
    e.preventDefault();
    state.current = { id, order: [...ids] };
    setInProgress(id);
    setPreview([...ids]);
    const move = (ev: globalThis.PointerEvent) => {
      const s = state.current;
      if (!s) return;
      const under = document.elementFromPoint(ev.clientX, ev.clientY)?.closest<HTMLElement>("[data-card-list]");
      const target = under ? Number(under.dataset.cardList) : null;
      if (!under || target === null || target === s.id) return;
      const r = under.getBoundingClientRect();
      const after = ev.clientX > r.left + r.width / 2 || ev.clientY > r.bottom - r.height / 4;
      // The card of the other family is not a place to land.
      if (!s.order.includes(target)) return;
      const without = s.order.filter((x) => x !== s.id);
      const j = without.indexOf(target);
      without.splice(after ? j + 1 : j, 0, s.id);
      if (without.join() === s.order.join()) return;
      s.order = without;
      setPreview(without);
    };
    const finish = () => {
      window.removeEventListener("pointermove", move);
      window.removeEventListener("pointerup", finish);
      window.removeEventListener("pointercancel", finish);
      const s = state.current;
      state.current = null;
      setInProgress(null);
      setPreview(null);
      if (s) release(s.order, s.id);
    };
    window.addEventListener("pointermove", move);
    window.addEventListener("pointerup", finish);
    window.addEventListener("pointercancel", finish);
  };

  // Pendant le geste, la grille montre l'ordre en cours (CSS `order`).
  const zone = {
    ref: (el: HTMLUListElement | null) => {
      if (!el) return;
      el.querySelectorAll<HTMLElement>("[data-card-list]").forEach((li) => {
        const i = preview ? preview.indexOf(Number(li.dataset.cardList)) : -1;
        li.style.order = i >= 0 ? String(i) : "";
      });
    },
  };
  return { inProgress, enter, zone };
}

// ── Les barres de la modale ──────────────────────────────────────────────────

const circleClass = `inline-flex size-11 shrink-0 items-center justify-center rounded-full text-encre sm:size-9 ${focus}`;

function Close({ onClose }: { onClose: () => void }) {
  return (
    <button type="button" onClick={onClose} aria-label="Fermer" title="Fermer (Échap)" className={`${circleClass} bg-canevas hover:bg-terre`}>
      <Icon name="close" size={16} />
    </button>
  );
}

function CreationBar({ onClose }: { onClose: () => void }) {
  return (
    <div className="flex justify-end px-4 py-2.5 sm:px-7 sm:py-3">
      <Close onClose={onClose} />
    </div>
  );
}

function ListBar({ onClose }: { onClose: () => void }) {
  return (
    <div className="flex items-center justify-between gap-3 px-4 py-2.5 sm:px-7 sm:py-3">
      <Link to={SECTION} className={`inline-flex min-h-11 items-center gap-1 rounded-full text-secondaire font-bold text-texte-discret no-underline hover:text-encre sm:min-h-9 ${focus}`}>
        <Icon name="chevronLeft" size={16} />
        Toutes les listes
      </Link>
      <Close onClose={onClose} />
    </div>
  );
}

// La tâche voisine : dans l'ordre de sa liste (à faire, puis faites).
function neighbourhood(todoset: TodosetProject | null, todoId: number) {
  if (!todoset) return null;
  for (const l of todoset.lists) {
    const continuation = [...openOf(l), ...l.completed];
    const i = continuation.findIndex((t) => t.id === todoId);
    if (i >= 0) return { list: l, i, n: continuation.length, before: continuation[i - 1]?.id, after: continuation[i + 1]?.id };
  }
  return null;
}

function TaskBar({ todoId, todoset, onClose }: { todoId: number; todoset: TodosetProject | null; onClose: () => void }) {
  const v = neighbourhood(todoset, todoId);
  const navigate = useNavigate();
  const arrow = (target: number | undefined, name: "chevronLeft" | "chevronRight", label: string) =>
    target ? (
      <Link to={`${SECTION}/todos/${target}`} aria-label={label} title={label} className={`${circleClass} hover:bg-canevas`}>
        <Icon name={name} size={16} />
      </Link>
    ) : (
      <span aria-hidden="true" className={`${circleClass} text-encre/20`}>
        <Icon name={name} size={16} />
      </span>
    );
  return (
    <div
      className="flex items-center justify-between gap-2 px-3 py-2.5 sm:px-5 sm:py-3"
      onKeyDown={(e) => {
        // ← et → passent d'une tâche à l'autre quand le focus est dans la barre.
        if (!v) return;
        if (e.key === "ArrowLeft" && v.before) navigate(`${SECTION}/todos/${v.before}`);
        if (e.key === "ArrowRight" && v.after) navigate(`${SECTION}/todos/${v.after}`);
      }}
    >
      {v ? (
        <Link
          to={`${SECTION}/todolists/${v.list.id}`}
          className={`inline-flex min-h-11 min-w-0 max-w-[60%] items-center gap-1.5 rounded-full bg-canevas pl-2.5 pr-3.5 text-bouton font-bold text-encre no-underline hover:bg-terre sm:min-h-9 ${focus}`}
        >
          <Icon name="chevronLeft" size={16} />
          <span className="truncate">{v.list.title}</span>
        </Link>
      ) : (
        <Link to={SECTION} className={`inline-flex min-h-11 items-center gap-1.5 rounded-full bg-canevas pl-2.5 pr-3.5 text-bouton font-bold text-encre no-underline hover:bg-terre sm:min-h-9 ${focus}`}>
          <Icon name="chevronLeft" size={16} />
          Toutes les listes
        </Link>
      )}
      <span className="flex items-center gap-1">
        {v && v.n > 1 && (
          <>
            {arrow(v.before, "chevronLeft", "Tâche précédente")}
            <span className="min-w-[52px] text-center text-libelle tabular-nums text-texte-discret">
              {v.i + 1} sur {v.n}
            </span>
            {arrow(v.after, "chevronRight", "Tâche suivante")}
          </>
        )}
        <Close onClose={onClose} />
      </span>
    </div>
  );
}
