import { useEffect, useMemo, useRef, useState, type ReactNode, type RefObject } from "react";
import { projectTodosetKey, type ProjectTasks } from "../../api/projectTodoset";
import { useUpdateHubList } from "../../api/hubTodolists";
import type { ProjectTodolist } from "../../api/projectTodolist";
import { useFollowRecording } from "../../api/recordingThread";
import { useRecordingAction, useRecordingActions } from "../../api/recordingActions";
import { dayAndMonth } from "../../lib/dates";
import { Avatar } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { Comments, richBody, type Announce, type Target } from "./RecordingThread";
import { copyText, ItemActions } from "./ItemActions";
import { ListFiles } from "./ListFiles";
import { ListForm } from "./ListForm";
import { DeleteList, ListMenu, type MenuItem } from "./TodolistPage";
import { COLLECTIVE } from "./taskBucket";
import { TaskSteps } from "./TaskSteps";
import { TaskTool } from "./Tasks";
import { doneOutOf } from "./miniProject";

// A mini-project (Michael, 2027-01-01): a list of the hub's « Tâches » section with an
// objective, someone responsible, an end, its steps, a discussion and its files. One
// page, no tabs: what is to do on the left, what is said and kept on the right.

const focus = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const pad = "px-[18px] sm:px-8";

export function MiniProject({
  data,
  title: heading,
  announce,
  text,
  setText,
}: {
  data: ProjectTodolist;
  title: RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  text: string;
  setText: (t: string) => void;
}) {
  const { list, project, fraction } = data;
  const hubId = project.hub_id;
  const writable = project.writable && list.status === "active";
  const [editing, setEditing] = useState(false);
  const [deletion, setDeletion] = useState(false);
  const [history, setHistory] = useState(0);
  const menu = useRef<HTMLButtonElement>(null);
  const [backToMenu, setBackToMenu] = useState(0);
  useEffect(() => {
    if (backToMenu > 0) menu.current?.focus();
  }, [backToMenu]);

  const keys = useMemo(() => [projectTodosetKey(COLLECTIVE)], []);
  const target: Target = { ...data, kind: "liste", recordingId: list.id, keys };
  const tool: ProjectTasks = useMemo(
    () => ({
      date: data.date,
      project: { ...project, tools: {} },
      todoset: { ...data.todoset, shown_finished_lists: true, free: { list_id: null, tasks: [], completed: [] }, lists: [list] },
    }),
    [data, project, list],
  );

  const update = useUpdateHubList(hubId, list.id);
  const follow = useFollowRecording(list.id, keys);
  const bookmarked = useRecordingActions(list.id, hubId).data?.bookmarked ?? false;
  const bookmark = useRecordingAction(list.id);
  const failed = () => announce("Le changement n'a pas pu être enregistré. Réessaie.");

  const extra: MenuItem[] = [
    ...(writable
      ? [{ label: "Repasser en liste simple", onClick: () => update.mutate({ mini_project: false }, { onSuccess: () => announce("Le mini-projet est redevenu une liste. Ses tâches n'ont pas changé."), onError: failed }) }]
      : []),
    {
      label: target.subscriber ? "Ne plus suivre la discussion" : "Suivre la discussion",
      onClick: () =>
        follow.mutate(
          { hubId, suivre: !target.subscriber },
          { onSuccess: () => announce(target.subscriber ? "Tu ne suis plus la discussion." : "Tu suis la discussion : tu seras prévenu·e à chaque message."), onError: failed },
        ),
    },
    {
      label: bookmarked ? "Retirer le signet" : "Mettre un signet",
      onClick: () => bookmark.mutate({ hubId, path: "bookmark", method: bookmarked ? "DELETE" : "POST" }, { onSuccess: () => announce(bookmarked ? "Signet retiré." : "Signet posé."), onError: failed }),
    },
  ];

  if (editing) {
    const close = () => {
      setEditing(false);
      setBackToMenu((n) => n + 1);
    };
    return (
      <div className={`${pad} pb-8 pt-6`}>
        <h1 ref={heading} tabIndex={-1} className="sr-only">
          {list.title}
        </h1>
        <ListForm
          mode="mini"
          list={list}
          hubId={hubId}
          onCancel={close}
          onDone={() => {
            announce("Mini-projet mis à jour.");
            close();
          }}
        />
      </div>
    );
  }

  const percent = fraction.total ? Math.round((fraction.done / fraction.total) * 100) : 0;
  const late = !!list.ends_on && list.ends_on < data.date && fraction.done < fraction.total;
  const choose = (label: string) =>
    writable ? (
      <button type="button" onClick={() => setEditing(true)} className={`-my-2.5 inline-flex min-h-11 items-center rounded text-base font-bold text-prune underline underline-offset-[3px] ${focus}`}>
        {label}
      </button>
    ) : (
      "Non précisé"
    );

  return (
    <div data-testid="mini-project">
      <header className={`${pad} flex flex-col gap-4 border-b border-encre/12 pb-6 pt-5`}>
        <div className="flex items-start gap-2">
          <div className="flex min-w-0 flex-1 flex-col gap-1.5">
            {list.status === "archived" && <span className="self-start rounded-full bg-tuile-lavande px-2.5 py-0.5 text-pastille font-bold text-encre-douce">Archivé</span>}
            <h1 ref={heading} tabIndex={-1} data-free-title="" className="m-0 pt-1 text-2xl font-black leading-[1.2] tracking-[-0.01em] text-encre [overflow-wrap:anywhere] focus:outline-none sm:text-[30px]">
              {list.title}
            </h1>
            {list.objective && <p className="m-0 text-base leading-snug text-encre-douce sm:text-[17px]">{list.objective}</p>}
          </div>
          <div className="flex flex-none items-center">
            <button type="button" aria-label="Copier le lien" title="Copier le lien" onClick={() => copyText(window.location.href, announce)} className={`hidden size-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre sm:inline-flex ${focus}`}>
              <Icon name="link" size={18} />
            </button>
            {project.writable && (
              <ListMenu
                data={data}
                projectId={COLLECTIVE}
                title={heading}
                announce={announce}
                trigger={menu}
                editLabel="Modifier le mini-projet"
                extra={extra}
                onEdit={() => setEditing(true)}
                onDelete={() => setDeletion(true)}
                onHistory={() => setHistory((n) => n + 1)}
              />
            )}
          </div>
        </div>
        {deletion && (
          <DeleteList
            data={data}
            projectId={COLLECTIVE}
            title={heading}
            announce={announce}
            fromAcademy={null}
            onClose={() => {
              setDeletion(false);
              window.setTimeout(() => menu.current?.focus());
            }}
          />
        )}
        {list.description_html && <div className={richBody} dangerouslySetInnerHTML={{ __html: list.description_html }} />}

        <dl className="m-0 flex flex-wrap gap-x-6 gap-y-3 sm:gap-x-9">
          <Fact name="Responsable">
            {list.responsible ? (
              <span className="flex items-center gap-2">
                <Avatar name={list.responsible.name} size={26} />
                {list.responsible.name}
              </span>
            ) : (
              choose("À choisir")
            )}
          </Fact>
          <Fact name="Fin">
            {list.ends_on ? (
              <span className={late ? "text-ton-erreur" : ""}>
                {dayAndMonth(list.ends_on)} {list.ends_on.slice(0, 4)}
              </span>
            ) : (
              choose("À fixer")
            )}
          </Fact>
          <Fact name="Accès">
            {list.access_groups?.length ? (
              <span className="flex items-center gap-1.5">
                <Icon name="cadenas" size={16} />
                {list.access_groups.map((g) => g.name).join(", ")}
              </span>
            ) : (
              "Toute l'équipe"
            )}
          </Fact>
        </dl>

        <div className="flex flex-col gap-1.5">
          <div aria-hidden="true" className="h-2 overflow-hidden rounded-full bg-terre">
            <div className="h-full bg-vert-action" style={{ width: `${percent}%` }} />
          </div>
          <p className="m-0 flex justify-between text-sm text-texte-discret">
            <span>{fraction.total === 0 ? "Aucune tâche pour l'instant" : doneOutOf(fraction.done, fraction.total)}</span>
            {fraction.total > 0 && <b className="text-encre">{percent} %</b>}
          </p>
        </div>
      </header>

      <div className="sm:grid sm:grid-cols-[minmax(0,1fr)_320px]">
        <section aria-label="Étapes et tâches" className={`${pad} min-w-0 pb-8 pt-3.5`}>
          <TaskTool data={tool} projectId={COLLECTIVE} title={heading} taskPage listPage grouped body={<TaskSteps list={list} />} />
          {history > 0 && (
            <div className="mt-5">
              <ItemActions recordingId={list.id} hubId={hubId} announce={announce} name="ce mini-projet" withoutBookmark withoutLinkCopy history={{ request: history, return_to: menu }} />
            </div>
          )}
        </section>
        <div className="flex min-w-0 flex-col gap-7 bg-fond-vide px-[18px] pb-8 pt-6 sm:px-7">
          <Comments target={target} announce={announce} text={text} setText={setText} discussion />
          <ListFiles data={data} announce={announce} />
        </div>
      </div>
    </div>
  );
}

function Fact({ name, children }: { name: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-0.5">
      <dt className="text-[13.5px] leading-snug text-texte-discret">{name}</dt>
      <dd className="m-0 flex min-h-[26px] items-center text-base font-bold text-encre">{children}</dd>
    </div>
  );
}
