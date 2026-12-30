import { useCallback, useEffect, useId, useMemo, useRef, useState, type FormEvent } from "react";
import { ItemActions, copyText } from "./ItemActions";
import { useScrollToHash } from "../../lib/scrollToHash";
import { Link, useNavigate, useParams } from "react-router";
import { ApiError } from "../../api/client";
import { sendFile } from "../../api/directUpload";
import { projectTodosetKey, type ProjectTasks } from "../../api/projectTodoset";
import { useArchiveTodolist, usePutListToTrash, useProjectTodolist, useUpdateTodolist, type ProjectTodolist } from "../../api/projectTodolist";
import { type EditorHandle } from "../messaging/RichEditor";
import { useArrivalAnnouncement } from "./arrivalAnnouncement";
import { Body, secondaryButton as secondaryButtonClass, field as fieldClass, label as labelClass } from "./editing";
import { Comments, richBody as richBodyClass, type Announce, type Target } from "./RecordingThread";
import { TaskTool, EditingTitle } from "./Tasks";
import { ContextualMenu, contextualMenuItem as contextualMenuItemClass } from "./ContextualMenu";
import { useRecordingAction, useRecordingActions } from "../../api/recordingActions";
import { Icon } from "../../ui/Icon";
import { FROM_ACADEMY, ACADEMY_TASKS, useFromAcademy } from "./fromAcademy";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { useMigrateToTasks } from "../../api/hubTasks";
import { taskScreen, isCollective, bucketPages, routeBucket } from "./taskBucket";
import { AddGroup } from "./TasksOrganisation";
import { TransformInGroup } from "./TasksGroups";

// La page d'une liste de tâches (v1 todolists/show) : son nom (modifiable avec
// sa description), la fraction accomplie, la description, les abonnés et les
// abonnés, les tâches avec leurs gestes (cocher, ajouter), les groupes, les
// accomplies visibles, archiver, puis le fil de commentaires.

const buttonClass = "inline-flex min-h-11 items-center justify-center rounded-full px-4 text-bouton font-bold focus-visible:outline-2 focus-visible:outline-prune";
const READ_ONLY = "Tu lis ce projet sans pouvoir y écrire.";

// `inModal` : ouverte dans la modale de la section « Tâches » du collectif (TasksCards.tsx), qui porte
// elle-même le retour et la fermeture : le fil d'Ariane s'efface.
export function TodolistPage({ inModal = false }: { inModal?: boolean } = {}) {
  const { id: routeId, todolistId = "" } = useParams();
  // Sans `id` dans la route (/tasks/todolists/:id) : la section « Tâches » du collectif.
  const id = routeBucket(routeId);
  // Ouverte depuis Academy › Tâches : le fil et les retours y reviennent.
  const fromAcademy = useFromAcademy();
  const back = fromAcademy ? ACADEMY_TASKS : taskScreen(id);
  const valid = (isCollective(id) || /^[1-9]\d*$/.test(id)) && /^[1-9]\d*$/.test(todolistId);
  const query = useProjectTodolist(valid ? id : "", valid ? todolistId : "");
  const heading = useRef<HTMLHeadingElement>(null);
  const data = query.data;
  const [announcement, setAnnouncement] = useState("");
  const [text, setText] = useState("");

  const timer = useRef<number | undefined>(undefined);
  const announce: Announce = useCallback((t) => {
    setAnnouncement("");
    window.clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setAnnouncement(t), 50);
  }, []);
  useEffect(() => () => window.clearTimeout(timer.current), []);
  useArrivalAnnouncement(Boolean(data), heading, announce);

  const notFound = !valid || (!data && query.error instanceof ApiError && [403, 404].includes(query.error.status));
  // Arriver sur la page pose le focus sur son titre dès qu'il est là, une fois.
  const ready = Boolean(data) || notFound || query.isError;
  const focusSet = useRef(false);
  useEffect(() => {
    if (!ready || focusSet.current) return;
    focusSet.current = true;
    heading.current?.focus();
  }, [ready]);
  // `#gestes-de-l-element` (« Déplacer ou copier » de l'onglet Tâches) : la liste
  // se charge après coup, on défile jusqu'aux gestes une fois affichée.
  useScrollToHash(ready);

  return (
    <div className={`flex flex-col gap-5 pb-10 ${inModal ? "" : "max-w-[860px]"}`}>
      {!inModal && (
      <nav aria-label="Fil d'Ariane" className="flex flex-wrap items-center gap-x-2 text-sm">
        <Link
          to={valid || fromAcademy ? back : "/projects"}
          className="inline-flex min-h-11 items-center gap-1 font-bold text-prune no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">←</span>
          {fromAcademy ? "Academy › Tâches" : data ? data.todoset.title : "Tâches"}
        </Link>
        {data && !isCollective(id) && <span className="min-w-0 text-texte-discret [overflow-wrap:anywhere]">{data.projet.name}</span>}
      </nav>
      )}

      <p role="status" className="sr-only">
        {announcement}
      </p>

      {notFound ? (
        <>
          <h1 ref={heading} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Liste introuvable
          </h1>
          <p className="m-0 text-encre-douce">
            Cette liste est introuvable, ou tu n'y as pas accès.{" "}
            <Link
              to={valid || fromAcademy ? back : "/projects"}
              className="font-bold text-prune underline focus-visible:outline-2 focus-visible:outline-prune"
            >
              {fromAcademy ? "Voir les tâches d'Academy" : valid ? (isCollective(id) ? "Voir les tâches" : "Voir les tâches du projet") : "Voir les projets"}
            </Link>
          </p>
        </>
      ) : data ? (
        <Page data={data} projetId={id} titre={heading} announce={announce} texte={text} setText={setText} fromAcademy={fromAcademy} />
      ) : query.isError ? (
        <>
          <h1 ref={heading} tabIndex={-1} className="m-0 text-2xl font-black text-encre focus:outline-none">
            Liste de tâches
          </h1>
          <div role="alert" className="flex flex-wrap items-center gap-3">
            <p className="m-0">Impossible de charger la liste.</p>
            <button type="button" onClick={() => void query.refetch().finally(() => heading.current?.focus())} className={`${buttonClass} bg-vert-action text-white`}>
              Réessayer
            </button>
          </div>
        </>
      ) : (
        <p role="status" className="text-texte-discret">
          Chargement de la liste…
        </p>
      )}
    </div>
  );
}

type PropsPage = {
  data: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  texte: string;
  setText: (t: string) => void;
  fromAcademy: boolean;
};

function Page({ data, projetId: projectId, titre: heading, announce, texte: text, setText, fromAcademy }: PropsPage) {
  const { liste: list, projet: project, fraction } = data;
  const [editing, setEditing] = useState(false);
  const [renaming, setRenaming] = useState(false);
  const [deletion, setDeletion] = useState(false);
  const [openGroup, setOpenGroup] = useState(false);
  const [transformation, setTransformation] = useState(false);
  const navigate = useNavigate();
  const otherLists = data.todoset.autres_listes ?? [];
  const organize = project.writable && list.status === "active";
  const rename = useUpdateTodolist(projectId, list.id);
  // « Historique des modifications » du menu ··· : ouvre le panneau des gestes, plus bas.
  const [history, setHistory] = useState(0);
  // « Modifier la liste » vit dans le menu ··· : le focus y revient après l'édition.
  const edit = useRef<HTMLButtonElement>(null);
  // Le focus revient à « Modifier la liste » APRÈS le rendu qui le fait réapparaître.
  const [backToButton, setBackToButton] = useState(0);
  useEffect(() => {
    if (backToButton > 0) edit.current?.focus();
  }, [backToButton]);

  const target: Target = {
    ...data,
    genre: "liste",
    recordingId: list.id,
    cles: [projectTodosetKey(projectId)],
  };
  // L'outil Tâches, réduit à cette liste : mêmes lignes, mêmes gestes que l'onglet.
  const tool: ProjectTasks = useMemo(
    () => ({
      date: data.date,
      projet: { ...project, outils: {} },
      todoset: { ...data.todoset, listes_terminees_affichees: true, libres: { list_id: null, taches: [], terminees: [] }, listes: [list] },
    }),
    [data, project, list],
  );
  const archived = list.status === "archived";

  return (
    <>
      <article className="carte-page rounded-2xl border border-encre/10 bg-white p-5 shadow-sm sm:p-7">
        {archived && <span className="rounded-full bg-tuile-lavande px-2 py-0.5 text-xs font-bold text-encre-douce">Archivée</span>}
        {editing ? (
          <>
            <h1 ref={heading} tabIndex={-1} className="sr-only">
              {list.title}
            </h1>
            <Editing
              data={data}
              projetId={projectId}
              announce={announce}
              fermer={() => {
                setEditing(false);
                setBackToButton((n) => n + 1);
              }}
            />
          </>
        ) : (
          <>
            <div className="mt-2 flex items-start gap-2">
              {renaming ? (
                <>
                  <h1 ref={heading} tabIndex={-1} className="sr-only">
                    {list.title}
                  </h1>
                  <EditingTitle
                    valeur={list.title}
                    libelle="Nom de la liste"
                    className="text-[clamp(1.5rem,4.5vw,2rem)] font-black"
                    onClose={() => {
                      setRenaming(false);
                      window.setTimeout(() => heading.current?.focus());
                    }}
                    enregistrer={(title, end) =>
                      rename.mutate(
                        { hubId: project.hub_id, title },
                        { onSuccess: () => announce(`Liste renommée « ${title} ».`), onError: () => announce("La liste n'a pas pu être renommée."), onSettled: end },
                      )
                    }
                  />
                </>
              ) : (
                <h1
                  ref={heading}
                  tabIndex={-1}
                  title={data.edit ? "Double clic pour renommer" : undefined}
                  onDoubleClick={data.edit ? () => setRenaming(true) : undefined}
                  className="m-0 min-w-0 flex-1 text-[clamp(1.5rem,4.5vw,2rem)] font-black leading-tight text-encre [overflow-wrap:anywhere] focus:outline-none"
                >
                  {list.title}
                </h1>
              )}
              <div className="ml-auto flex flex-none items-center gap-1">
                <button
                  type="button"
                  aria-label="Copier le lien"
                  title="Copier le lien"
                  onClick={() => copyText(window.location.href, announce)}
                  className="inline-flex h-11 w-11 items-center justify-center rounded-lg text-texte-discret hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
                >
                  <Icon name="link" size={20} />
                </button>
                <BookmarkButton recordingId={list.id} hubId={project.hub_id} announce={announce} />
                {project.writable && (
                  <ListMenu
                    data={data}
                    projetId={projectId}
                    titre={heading}
                    announce={announce}
                    trigger={edit}
                    onEdit={() => setEditing(true)}
                    onDelete={() => setDeletion(true)}
                    onHistory={() => setHistory((n) => n + 1)}
                    onAddGroup={organize ? () => setOpenGroup(true) : undefined}
                    onTransform={organize && otherLists.length > 0 ? () => setTransformation(true) : undefined}
                  />
                )}
              </div>
            </div>
            <Fraction done={fraction.done} total={fraction.total} />
            {list.description_html && <div className={`${richBodyClass} mt-3`} dangerouslySetInnerHTML={{ __html: list.description_html }} />}
            {organize && (
              <AddGroup
                listeId={list.id}
                titleList={list.title}
                hubId={project.hub_id}
                projetId={projectId}
                announce={announce}
                ouvert={openGroup}
                onOpenChange={setOpenGroup}
                withoutButton
                focusBack={edit}
              />
            )}
            {organize && transformation && (
              <TransformInGroup
                liste={list}
                autres={otherLists}
                withDescription={!!list.description_html}
                hubId={project.hub_id}
                projetId={projectId}
                announce={announce}
                onClose={() => {
                  setTransformation(false);
                  window.setTimeout(() => edit.current?.focus());
                }}
                onDone={(target) => {
                  const name = otherLists.find((l) => l.id === target)?.title ?? "";
                  navigate(`${bucketPages(projectId)}/todolists/${target}${fromAcademy ? FROM_ACADEMY : ""}`, {
                    state: { annonce: `« ${list.title} » est maintenant un groupe de la liste « ${name} ».` },
                  });
                }}
              />
            )}
            {deletion && (
              <DeleteList
                data={data}
                projetId={projectId}
                titre={heading}
                announce={announce}
                fromAcademy={fromAcademy}
                onClose={() => {
                  setDeletion(false);
                  window.setTimeout(() => edit.current?.focus());
                }}
              />
            )}
          </>
        )}
      </article>

      <section aria-label="Tâches de la liste" className="carte-page rounded-2xl border border-encre/10 bg-white px-4 py-3 shadow-sm sm:px-6">
        <TaskTool data={tool} projetId={projectId} titre={heading} taskPage listPage fromAcademy={fromAcademy} />
      </section>

      {project.writable && <Actions data={data} projetId={projectId} titre={heading} announce={announce} fromAcademy={fromAcademy} />}

      <ItemActions
        recordingId={list.id}
        hubId={project.hub_id}
        announce={announce}
        nom="cette liste"
        withoutBookmark
        withoutLinkCopy
        historique={project.writable ? { request: history, retour: edit } : undefined}
      />

      <Comments cible={target} announce={announce} texte={text} setText={setText} followToTitle />
    </>
  );
}

// « 2/4 accomplies » et son camembert, comme la v1.
function Fraction({ done, total }: { done: number; total: number }) {
  const angle = total > 0 ? Math.round((done * 360) / total) : 0;
  return (
    <p className="m-0 mt-3 flex items-center gap-2 text-sm text-texte-discret">
      <span
        aria-hidden="true"
        className="relative h-5 w-5 flex-none rounded-full"
        style={{ background: `conic-gradient(var(--color-vert-action) ${angle}deg, var(--color-piste-switch) 0deg)` }}
      >
        <span className="absolute inset-[3px] rounded-full bg-white" />
      </span>
      {total === 0 ? "Aucune tâche pour l'instant" : `${done}/${total} accomplie${done > 1 ? "s" : ""}`}
    </p>
  );
}

// Renommer la liste et changer sa description (v1 : `rename`, depuis sa page).
function Editing({ data, projetId: projectId, announce, fermer: close }: { data: ProjectTodolist; projetId: string; announce: Announce; fermer: () => void }) {
  const { liste: list, edit, projet: project } = data;
  const save = useUpdateTodolist(projectId, list.id);
  const ids = useId();
  const [name, setName] = useState(list.title);
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  // Un fichier encore en route : le message se rattache à l'éditeur, pas au nom.
  const [editorError, setEditorError] = useState<string | null>(null);
  const [nErrorEditor, setNErrorEditor] = useState(0);
  const nameField = useRef<HTMLInputElement>(null);
  const editor = useRef<EditorHandle>(null);
  const editable = Boolean(edit?.description_editable);

  useEffect(() => {
    nameField.current?.focus();
  }, []);

  const fail = (errorText: string) => {
    setError(errorText);
    setNError((n) => n + 1);
    nameField.current?.focus();
  };

  const send = (e: FormEvent) => {
    e.preventDefault();
    if (save.isPending) return;
    const heading = name.trim();
    setEditorError(null);
    if (!heading) return fail("Donne un nom à la liste.");
    if (editable && editor.current?.inProgress()) {
      setEditorError("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
      setNErrorEditor((n) => n + 1);
      editor.current.focus();
      return;
    }
    save.mutate(
      { hubId: project.hub_id, title: heading, description: editable ? (editor.current?.html() ?? "") : undefined },
      {
        onSuccess: () => {
          announce("Liste mise à jour.");
          close();
        },
        onError: (err) => fail(err instanceof ApiError && err.code === "read_only_project" ? READ_ONLY : "La liste n'a pas pu être enregistrée. Réessaie."),
      },
    );
  };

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
      aria-label="Modifier la liste"
      className="mt-2 flex flex-col gap-4"
    >
      <div className="flex flex-col gap-1">
        <label htmlFor={`${ids}-nom`} className={labelClass}>
          Nom de la liste
        </label>
        <input
          ref={nameField}
          id={`${ids}-nom`}
          type="text"
          value={name}
          autoComplete="off"
          maxLength={500}
          readOnly={save.isPending}
          aria-invalid={error ? true : undefined}
          aria-describedby={error ? `${ids}-erreur` : undefined}
          onChange={(e) => setName(e.target.value)}
          className={`${fieldClass} font-bold`}
        />
        {error && (
          <p key={nError} id={`${ids}-erreur`} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
      </div>
      {editable ? (
        <Body
          ids={ids}
          editor={editor}
          initial={edit?.description_source_html ?? ""}
          libelle="Description (facultative)"
          erreur={editorError ?? undefined}
          cle={nErrorEditor}
          upload={(f) => sendFile(f, { hubId: project.hub_id })}
        />
      ) : (
        <p className="m-0 text-sm text-encre-douce">
          La description porte un élément que cet écran ne sait pas garder (une vidéo ou un cadre intégré) : elle reste telle quelle.
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button
          type="submit"
          aria-disabled={save.isPending || undefined}
          className={`${buttonClass} bg-vert-action text-white focus-visible:outline-offset-2 aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          {save.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={close} className={secondaryButtonClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// Le signet de la liste : une icône à côté de son titre (posé ou retiré, même route que « Signets »).
function BookmarkButton({ recordingId, hubId, announce }: { recordingId: number; hubId: number; announce: Announce }) {
  const actions = useRecordingActions(recordingId, hubId).data;
  const action = useRecordingAction(recordingId);
  if (!actions || typeof actions.writable !== "boolean") return null;
  const set = actions.bookmarked ?? false;
  return (
    <button
      type="button"
      aria-pressed={set}
      aria-label="Signet"
      title={set ? "Retirer le signet" : "Mettre un signet"}
      aria-disabled={action.isPending || undefined}
      onClick={() => {
        if (action.isPending) return;
        action.mutate(
          { hubId, chemin: "bookmark", method: set ? "DELETE" : "POST" },
          { onSuccess: () => announce(set ? "Signet retiré." : "Signet posé."), onError: () => announce("Le signet n'a pas pu être enregistré.") },
        );
      }}
      className={`inline-flex h-11 w-11 items-center justify-center rounded-lg hover:bg-survol-liste focus-visible:outline-2 focus-visible:outline-prune aria-disabled:opacity-60 ${set ? "text-prune [&_path]:fill-current" : "text-texte-discret hover:text-encre"}`}
    >
      <Icon name="bookmarks" size={20} />
    </button>
  );
}

// Le menu ··· de la liste, à droite de son titre : modifier, archiver, supprimer (une liste vide seulement).
function ListMenu({
  data,
  projetId: projectId,
  titre: heading,
  announce,
  trigger,
  onEdit,
  onDelete,
  onHistory,
  onAddGroup,
  onTransform,
}: {
  data: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  trigger: React.RefObject<HTMLButtonElement | null>;
  onEdit: () => void;
  onDelete: () => void;
  onHistory: () => void;
  onAddGroup?: () => void;
  onTransform?: () => void;
}) {
  const { liste: list, projet: project, fraction } = data;
  const [open, setOpen] = useState(false);
  const idMenu = useId();
  const archive = useArchiveTodolist(projectId, list.id);
  const archived = list.status === "archived";
  const empty = fraction.total === 0;
  const close = (render: boolean) => {
    setOpen(false);
    if (render) window.setTimeout(() => trigger.current?.focus());
  };
  const label = `Actions de la liste ${list.title}`;
  return (
    <div className="relative">
      <button
        ref={trigger}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? idMenu : undefined}
        aria-label={label}
        title={label}
        onClick={() => setOpen((o) => !o)}
        className="inline-flex h-11 w-11 items-center justify-center rounded-lg text-xl leading-none text-texte-discret hover:bg-survol-liste hover:text-encre focus-visible:outline-2 focus-visible:outline-prune"
      >
        <span aria-hidden="true">···</span>
      </button>
      <ContextualMenu id={idMenu} ouvert={open} libelle={label} triggerRef={trigger} onClose={close}>
        {data.edit && (
          <button
            type="button"
            role="menuitem"
            className={contextualMenuItemClass}
            onClick={() => {
              close(false);
              onEdit();
            }}
          >
            Modifier la liste
          </button>
        )}
        {onAddGroup && (
          <button
            type="button"
            role="menuitem"
            className={contextualMenuItemClass}
            onClick={() => {
              close(false);
              onAddGroup();
            }}
          >
            Ajouter un groupe
          </button>
        )}
        {onTransform && (
          <button
            type="button"
            role="menuitem"
            className={contextualMenuItemClass}
            onClick={() => {
              close(false);
              onTransform();
            }}
          >
            Transformer en groupe d'une autre liste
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
              { hubId: project.hub_id, archiver: !archived },
              {
                onSuccess: () => announce(archived ? "Liste restaurée." : "Liste archivée."),
                onError: (e) => {
                  announce(
                    e instanceof ApiError && e.code === "read_only_project"
                      ? READ_ONLY
                      : archived
                        ? "La liste n'a pas pu être restaurée."
                        : "La liste n'a pas pu être archivée.",
                  );
                  window.setTimeout(() => heading.current?.focus());
                },
              },
            );
          }}
        >
          {archived ? "Restaurer" : "Archiver"}
        </button>
        <button
          type="button"
          role="menuitem"
          className={contextualMenuItemClass}
          onClick={() => {
            close(false);
            onHistory();
          }}
        >
          Historique des modifications
        </button>
        <button
          type="button"
          role="menuitem"
          aria-disabled={!empty || undefined}
          aria-describedby={empty ? undefined : `${idMenu}-vide`}
          title={empty ? undefined : "Une liste se supprime quand elle n'a plus aucune tâche."}
          className={contextualMenuItemClass.replace("text-encre", "text-alerte")}
          onClick={() => {
            if (!empty) return;
            close(false);
            onDelete();
          }}
        >
          Supprimer
        </button>
        {!empty && (
          <p id={`${idMenu}-vide`} className="m-0 px-3 pb-2 text-xs text-texte-discret">
            Possible quand la liste n'a plus aucune tâche.
          </p>
        )}
      </ContextualMenu>
    </div>
  );
}

// « Supprimer » une liste vide : elle part à la corbeille, après confirmation.
function DeleteList({
  data,
  projetId: projectId,
  titre: heading,
  announce,
  fromAcademy,
  onClose,
}: {
  data: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  fromAcademy: boolean;
  onClose: () => void;
}) {
  const { liste: list, projet: project } = data;
  const navigate = useNavigate();
  const trash = usePutListToTrash(projectId, list.id);
  const [error, setError] = useState<string | null>(null);
  return (
    <div className="mt-4 flex flex-col gap-2">
      <ConfirmationOnline
        texte={`Supprimer la liste « ${list.title} » ?`}
        libelle="Supprimer"
        namedByQuestion
        danger
        envoi={trash.isPending}
        onConfirm={() => {
          if (trash.isPending) return;
          trash.mutate(project.hub_id, {
            onSuccess: () => navigate(fromAcademy ? ACADEMY_TASKS : taskScreen(projectId), { state: { annonce: `Liste « ${list.title} » supprimée.` } }),
            onError: (e) => {
              if (e instanceof ApiError && e.code === "read_only_project") {
                announce(READ_ONLY);
                window.setTimeout(() => heading.current?.focus());
                return;
              }
              setError("La liste n'a pas pu être supprimée.");
            },
          });
        }}
        onCancel={onClose}
      />
      {error && (
        <p role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}

// « Déplacer vers Tâches » : la liste d'un projet rejoint la section du collectif (hors projet).
function Actions({
  data,
  projetId: projectId,
  fromAcademy,
}: {
  data: ProjectTodolist;
  projetId: string;
  titre: React.RefObject<HTMLHeadingElement | null>;
  announce: Announce;
  fromAcademy: boolean;
}) {
  const { liste: list, projet: project } = data;
  const navigate = useNavigate();
  const [error, setError] = useState<string | null>(null);
  const [nError, setNError] = useState(0);
  const migratable = !isCollective(projectId) && !fromAcademy;
  const migrate = useMigrateToTasks(projectId);
  const [confirmMigration, setConfirmMigration] = useState(false);
  const migrationTrigger = useRef<HTMLButtonElement>(null);
  if (!migratable) return null;

  return (
    <div className="flex flex-col gap-2">
      <ul aria-label="Gestes sur la liste" className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        <li>
          <button
            id="deplacer-vers-taches"
            ref={migrationTrigger}
            type="button"
            aria-expanded={confirmMigration}
            onClick={() => setConfirmMigration(true)}
            className={secondaryButtonClass}
          >
            Déplacer vers Tâches
          </button>
        </li>
      </ul>
      {confirmMigration && (
        <ConfirmationOnline
          texte="Déplacer cette liste dans Tâches ? Elle quitte le projet avec ses groupes, ses tâches et ses commentaires, et tous les membres actifs du collectif la verront."
          libelle="Déplacer vers Tâches"
          namedByQuestion
          envoi={migrate.isPending}
          onConfirm={() => {
            if (migrate.isPending) return;
            migrate.mutate(
              { recordingId: list.id, hubId: project.hub_id },
              {
                onSuccess: () => navigate(`/tasks/todolists/${list.id}`, { state: { annonce: `« ${list.title} » est maintenant dans Tâches.` } }),
                onError: (e) => {
                  setConfirmMigration(false);
                  setError(e instanceof ApiError && e.code === "read_only_project" ? READ_ONLY : "La liste n'a pas pu être déplacée vers Tâches.");
                  setNError((n) => n + 1);
                  window.setTimeout(() => migrationTrigger.current?.focus());
                },
              },
            );
          }}
          onCancel={() => {
            setConfirmMigration(false);
            window.setTimeout(() => migrationTrigger.current?.focus());
          }}
        />
      )}
      {error && (
        <p key={nError} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
    </div>
  );
}
