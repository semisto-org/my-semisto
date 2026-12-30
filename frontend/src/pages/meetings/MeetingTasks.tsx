import { useEffect, useRef, useState, type FormEvent, type ReactNode } from "react";
import { Link } from "react-router";
import { ApiError } from "../../api/client";
import { useAddAction, useEditAction, useFileTask, useRemoveAction, useSettleAction, type FileTask, type MeetingAction, type MeetingPage, type Person } from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { SearchableList } from "../../ui/SearchableList";
import { button as buttonClass, createButton as createButtonClass, focus } from "../academy/AcademyLayout";
import { EmptyState, sectionTitle as sectionTitleClass, useRefocus, type Feedback } from "./Common";
import { TaskDetail, TaskDetailReading } from "./TaskDetail";

// The tasks of a meeting, after the v1 `meeting_actions/_section`: each action
// with its assignees and where its task lives, then, for whoever writes in the
// project, the gestures: settle it in session (and undo), file its task in the
// right project (an existing list, or a new one), edit it, remove it with a
// confirmation that names the task going to the trash, and add one. Once the
// meeting has ended, the section becomes « Tâches à ranger ».

const smallClass = `inline-flex min-h-11 min-w-11 items-center justify-center rounded-full border border-encre/14 bg-white px-3 text-sm font-bold text-encre aria-disabled:cursor-not-allowed aria-disabled:opacity-50 ${focus}`;
const smallDanger = smallClass.replace("border border-encre/14", "border-2 border-alerte").replace("text-encre", "text-alerte");
const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;
const labelClass = "flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce";
const link = `underline ${focus}`;
const primaryClass = `${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`;
const secondaryClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce`;

// Edit, remove and details wait behind the row on a device with a mouse; touch keeps them in sight.
const subtle = `${smallClass} md:pointer-fine:opacity-0 md:pointer-fine:group-hover/tache:opacity-100 md:pointer-fine:group-focus-within/tache:opacity-100`;

const settled = (a: MeetingAction) => a.state === "done_inline" || a.state === "todo_done" || a.state === "abandoned";

type Mode = { id: number; kind: "edit" | "file" | "remove" | "detail" } | null;

// `startAdding`: opened from the page's « + Une tâche », the add form is already there.
export function MeetingTasks({ m, feedback, startAdding = false }: { m: MeetingPage; feedback: Feedback; startAdding?: boolean }) {
  const title = useRef<HTMLHeadingElement>(null);
  const refocus = useRefocus();
  const [mode, setMode] = useState<Mode>(null);
  const [addition, setAddition] = useState(startAdding);
  const settle = useSettleAction(m.id);
  const remove = useRemoveAction(m.id);
  const busy = settle.isPending || remove.isPending;
  const ended = m.meeting_mode && m.status === "ended";
  const n = m.actions.length;

  const close = (a: MeetingAction, target: string) => {
    setMode(null);
    refocus(`${a.id}-${target}`);
  };

  const settleTask = (a: MeetingAction) => {
    if (busy) return;
    const wanted = a.state !== "done_inline";
    settle.mutate(
      { actionId: a.id, settled: wanted },
      {
        onSuccess: () => {
          feedback.announce(wanted ? `« ${a.body} » est réglé en séance.` : `« ${a.body} » n'est plus réglé en séance.`);
          refocus(`${a.id}-settle`);
        },
        onError: feedback.fail,
      },
    );
  };

  const destroy = (a: MeetingAction) => {
    if (busy) return;
    remove.mutate(a.id, {
      onSuccess: () => {
        setMode(null);
        feedback.announce(a.todo ? `« ${a.body} » est supprimée, sa tâche est à la corbeille.` : `« ${a.body} » est supprimée.`);
        title.current?.focus();
      },
      onError: feedback.fail,
    });
  };

  return (
    <section aria-labelledby="meeting-tasks" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-2">
        <div className="flex flex-wrap items-baseline gap-x-3">
          <h2 id="meeting-tasks" ref={title} tabIndex={-1} className={`${sectionTitleClass} outline-none`}>
            {ended ? "Tâches à ranger" : "Tâches"}
          </h2>
          {n > 0 && <span className="text-sm text-texte-discret">{`${n} ${n > 1 ? "tâches" : "tâche"}`}</span>}
        </div>
        {m.can_write && !addition && (
          <button type="button" data-focus="add-task" onClick={() => setAddition(true)} className={`${createButtonClass} gap-1.5`}>
            <span aria-hidden="true">+</span>Ajouter une tâche
          </button>
        )}
      </div>
      {ended && m.can_write && n > 0 && <p className="m-0 text-encre-douce">Range chaque tâche dans le bon projet, ou marque « Réglé » ce qui s'est fait en séance.</p>}

      {n === 0 ? (
        <EmptyState>{m.can_write ? "Pas encore de tâche. Ajoute-en une pour la suivre après la séance." : "Pas encore de tâche."}</EmptyState>
      ) : (
        <ul className="m-0 list-none divide-y divide-encre/7 border-y border-encre/7 p-0" data-testid="meeting-tasks">
          {m.actions.map((a) => (
            <li key={a.id} className="group/tache flex min-w-0 flex-col gap-2 py-3.5" data-testid="meeting-task">
              {mode?.id === a.id && mode.kind === "edit" ? (
                <EditForm m={m} a={a} feedback={feedback} onDone={() => close(a, "edit")} />
              ) : (
                <>
                  <Facts a={a} />
                  {m.can_write && mode?.id === a.id && mode.kind === "detail" && <TaskDetail m={m} a={a} feedback={feedback} onClose={() => close(a, "detail")} />}
                  {!m.can_write && mode?.id === a.id && mode.kind === "detail" && <TaskDetailReading a={a} onClose={() => close(a, "detail")} />}
                  {m.can_write && mode?.id === a.id && mode.kind === "file" && <FileForm m={m} a={a} feedback={feedback} onDone={() => close(a, "file")} />}
                  {m.can_write && mode?.id === a.id && mode.kind === "remove" && (
                    <div
                      role="group"
                      aria-labelledby={`task-${a.id}-remove-q`}
                      className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3"
                      data-testid="task-remove-confirm"
                      onKeyDown={(e) => {
                        if (e.key === "Escape") {
                          e.preventDefault();
                          close(a, "remove");
                        }
                      }}
                    >
                      <p id={`task-${a.id}-remove-q`} className="m-0 font-bold text-encre">
                        Supprimer cette tâche ?
                      </p>
                      {a.todo?.location && <p className="m-0 text-sm text-encre-douce">La tâche créée dans {a.todo.location} sera mise à la corbeille.</p>}
                      <div className="flex flex-wrap gap-2">
                        <button
                          type="button"
                          data-focus={`${a.id}-remove-yes`}
                          aria-disabled={busy || undefined}
                          onClick={() => destroy(a)}
                          className={smallDanger}
                        >
                          Oui, supprimer <span className="sr-only">« {a.body} »</span>
                        </button>
                        <button type="button" onClick={() => close(a, "remove")} className={smallClass}>
                          Non, la garder
                        </button>
                      </div>
                    </div>
                  )}
                  {!m.can_write && a.detail && mode?.id !== a.id && (
                    <div>
                      <button type="button" data-focus={`${a.id}-detail`} onClick={() => setMode({ id: a.id, kind: "detail" })} className={smallClass}>
                        Description et sous-tâches <span className="sr-only">« {a.body} »</span>
                      </button>
                    </div>
                  )}
                  {m.can_write && mode?.id !== a.id && (
                    <div className="flex flex-wrap items-center gap-2" role="group" aria-label={`Gestes sur « ${a.body} »`} data-task-gestures>
                      {a.state !== "todo_done" && (
                        <button type="button" data-focus={`${a.id}-settle`} aria-disabled={busy || undefined} onClick={() => settleTask(a)} className={smallClass}>
                          {a.state === "done_inline" ? "Annuler « réglé en séance »" : "Réglé"}
                          {a.state !== "done_inline" && (
                            <>
                              {" "}
                              <span className="sr-only">en séance : « {a.body} »</span>
                            </>
                          )}
                        </button>
                      )}
                      {a.state !== "done_inline" && (
                        <button
                          type="button"
                          data-focus={`${a.id}-file`}
                          onClick={() => {
                            setMode({ id: a.id, kind: "file" });
                            refocus(`${a.id}-file-first`);
                          }}
                          className={smallClass}
                        >
                          {a.todo ? "Ranger la tâche" : "En faire une tâche"} <span className="sr-only">« {a.body} »</span>
                        </button>
                      )}
                      {a.detail && (
                        <button type="button" data-focus={`${a.id}-detail`} onClick={() => setMode({ id: a.id, kind: "detail" })} className={subtle}>
                          Description et sous-tâches <span className="sr-only">« {a.body} »</span>
                        </button>
                      )}
                      <button type="button" data-focus={`${a.id}-edit`} onClick={() => setMode({ id: a.id, kind: "edit" })} className={subtle}>
                        Modifier <span className="sr-only">« {a.body} »</span>
                      </button>
                      <button
                        type="button"
                        data-focus={`${a.id}-remove`}
                        onClick={() => {
                          setMode({ id: a.id, kind: "remove" });
                          refocus(`${a.id}-remove-yes`);
                        }}
                        className={subtle}
                      >
                        Supprimer <span className="sr-only">« {a.body} »</span>
                      </button>
                    </div>
                  )}
                </>
              )}
            </li>
          ))}
        </ul>
      )}

      {m.can_write && addition && (
        <div className="rounded-xl bg-fond-vide p-4">
          <AddForm
            m={m}
            feedback={feedback}
            onClose={() => {
              setAddition(false);
              refocus("add-task");
            }}
          />
        </div>
      )}
    </section>
  );
}

function Facts({ a }: { a: MeetingAction }) {
  let state: ReactNode = "À trier";
  if (a.state === "done_inline") state = "Réglé en séance";
  else if (a.state === "todo_done") state = "Faite";
  else if (a.state === "abandoned") state = "Abandonnée";
  else if (a.todo)
    state = a.todo.url ? (
      <Link to={a.todo.url.replace(/^\/app/, "")} className={`inline-flex min-h-11 items-center ${link}`}>
        Tâche créée dans {a.todo.location ?? "un projet"}
      </Link>
    ) : (
      `Tâche créée dans ${a.todo.location ?? "un projet"}`
    );
  return (
    <div className="flex min-w-0 flex-col gap-0.5" data-task-facts>
      <p className={`m-0 break-words ${settled(a) ? "text-texte-discret line-through" : "text-encre"}`}>{a.body}</p>
      <p className="m-0 flex flex-wrap items-center gap-x-3 text-sm text-texte-discret">
        <span>{a.assignees.length > 0 ? a.assignees.join(", ") : "porteur à définir"}</span>
        <span>{state}</span>
        {a.carried && <span>Reprise de la dernière fois</span>}
        {a.added_by && <span>ajoutée par {a.added_by}</span>}
      </p>
      {a.no_access && <p className="m-0 text-sm font-bold text-ton-attention">{a.no_access}</p>}
    </div>
  );
}

// A field error: marked on the field, said once by a keyed alert, and the field
// takes the focus.
function useFieldError() {
  const [text, setText, key] = useAlertText();
  const props = (id: string) => (text ? { "aria-invalid": true as const, "aria-describedby": `${id}-erreur` } : {});
  const message = (id: string) =>
    text ? (
      <span key={key} id={`${id}-erreur`} role="alert" className="text-sm font-bold text-alerte">
        {text}
      </span>
    ) : null;
  return { texte: text, setText, cle: key, props, message };
}

const persons = (people: Person[], empty: string) => [{ valeur: "", libelle: empty }, ...people.map((p) => ({ valeur: String(p.id), libelle: p.name }))];

function AddForm({ m, feedback, onClose }: { m: MeetingPage; feedback: Feedback; onClose: () => void }) {
  const add = useAddAction(m.id);
  const [body, setBody] = useState("");
  const [project, setProject] = useState("");
  const [holder, setHolder] = useState("");
  const error = useFieldError();
  const bodyField = useRef<HTMLInputElement>(null);
  useEffect(() => bodyField.current?.focus(), []);
  useEffect(() => {
    if (error.texte) bodyField.current?.focus();
  }, [error.texte, error.cle]);

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (add.isPending) return;
    const t = body.trim();
    if (!t) return error.setText("Décris la tâche.");
    error.setText(null);
    add.mutate(
      {
        body: t,
        assignee_ids: holder ? [Number(holder)] : [],
        project_id: project ? Number(project) : null,
      },
      {
        onSuccess: () => {
          setBody("");
          setHolder("");
          feedback.announce(`« ${t} » est ajoutée aux tâches.`);
          bodyField.current?.focus();
        },
        onError: (x) => {
          if (x instanceof ApiError && x.code === "invalid") error.setText("Cette tâche n'a pas pu être enregistrée : vérifie sa description.");
          else feedback.fail(x);
        },
      },
    );
  };

  const projects = [
    { valeur: "", libelle: "La liste de cet événement" },
    ...(m.task_targets?.projects ?? []).map((p) => ({
      valeur: String(p.id),
      libelle: p.name,
    })),
  ];

  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape" && (e.target as HTMLElement).getAttribute("aria-expanded") !== "true") {
          e.preventDefault();
          onClose();
        }
      }}
      aria-label="Ajouter une tâche"
      className="grid gap-3 sm:grid-cols-2"
      data-testid="task-add-form"
    >
      <div className={`${labelClass} sm:col-span-2`}>
        <label htmlFor={"task-add-body"}>Description de la tâche</label>
        <input
          id={"task-add-body"}
          ref={bodyField}
          value={body}
          onChange={(e) => {
            setBody(e.target.value);
            if (error.texte) error.setText(null);
          }}
          placeholder="Décris la tâche…"
          autoComplete="off"
          className={fieldClass}
          {...error.props("task-add-body")}
        />
        {error.message("task-add-body")}
      </div>
      <div className={labelClass}>
        <span aria-hidden="true">Projet (optionnel)</span>
        <SearchableList etiquette="Projet (optionnel)" options={projects} valeur={project} onChoose={setProject} testId="task-add-project" />
      </div>
      <div className={labelClass}>
        <span aria-hidden="true">Porteur (optionnel)</span>
        <SearchableList etiquette="Porteur (optionnel)" options={persons(m.people, "Personne pour l'instant")} valeur={holder} onChoose={setHolder} testId="task-add-owner" />
      </div>
      <div className="flex flex-wrap items-center gap-2 sm:col-span-2">
        <button type="submit" aria-disabled={add.isPending || undefined} className={primaryClass}>
          {add.isPending ? "Ajout…" : "Ajouter"}
        </button>
        <button type="button" onClick={onClose} className={secondaryClass}>
          Fermer
        </button>
      </div>
    </form>
  );
}

function EditForm({ m, a, feedback, onDone }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; onDone: () => void }) {
  const edit = useEditAction(m.id);
  const refocus = useRefocus();
  const [body, setBody] = useState(a.body);
  const [ids, setIds] = useState<number[]>(a.assignee_ids);
  const error = useFieldError();
  const bodyField = useRef<HTMLInputElement>(null);
  const ident = `task-${a.id}-edit`;
  useEffect(() => bodyField.current?.focus(), []);
  useEffect(() => {
    if (error.texte) bodyField.current?.focus();
  }, [error.texte, error.cle]);

  const name = (id: number) => m.people.find((p) => p.id === id)?.name ?? a.assignees[a.assignee_ids.indexOf(id)] ?? "Quelqu'un";
  const remaining = m.people.filter((p) => !ids.includes(p.id));

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (edit.isPending) return;
    const t = body.trim();
    if (!t) return error.setText("Décris la tâche.");
    error.setText(null);
    edit.mutate(
      { actionId: a.id, body: t, assignee_ids: ids },
      {
        onSuccess: () => {
          feedback.announce(`« ${t} » est enregistrée.`);
          onDone();
        },
        onError: (x) => {
          if (x instanceof ApiError && x.code === "invalid") error.setText("Cette tâche n'a pas pu être enregistrée : vérifie sa description.");
          else feedback.fail(x);
        },
      },
    );
  };

  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape" && (e.target as HTMLElement).getAttribute("aria-expanded") !== "true") {
          e.preventDefault();
          onDone();
        }
      }}
      aria-label={`Modifier « ${a.body} »`}
      className="flex flex-col gap-3"
      data-testid="task-edit-form"
    >
      <div className={labelClass}>
        <label htmlFor={`${ident}-body`}>Description de la tâche</label>
        <input
          id={`${ident}-body`}
          ref={bodyField}
          value={body}
          onChange={(e) => {
            setBody(e.target.value);
            if (error.texte) error.setText(null);
          }}
          autoComplete="off"
          className={fieldClass}
          {...error.props(`${ident}-body`)}
        />
        {error.message(`${ident}-body`)}
      </div>
      <fieldset className="m-0 flex min-w-0 flex-col gap-2 border-0 p-0">
        <legend className="mb-1 p-0 text-sm font-bold text-encre-douce">Assignée à</legend>
        {ids.length === 0 ? (
          <p className="m-0 text-sm text-texte-discret">Personne pour l'instant.</p>
        ) : (
          <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
            {ids.map((id, i) => (
              <li key={id} className="inline-flex min-w-0 items-center gap-1 rounded-full bg-tuile-lavande pl-3 text-sm text-encre">
                <span className="min-w-0 break-words">{name(id)}</span>
                <button
                  type="button"
                  data-focus={`${ident}-person-${id}`}
                  onClick={() => {
                    const remainder = ids.filter((x) => x !== id);
                    setIds(remainder);
                    feedback.announce(`${name(id)} n'est plus assignée.`);
                    const next = remainder[i] ?? remainder[i - 1];
                    refocus(next ? `${ident}-person-${next}` : `${ident}-add-person`);
                  }}
                  className={`inline-flex min-h-11 min-w-11 items-center justify-center rounded-full font-bold text-encre-douce ${focus}`}
                >
                  <span aria-hidden="true">×</span>
                  <span className="sr-only">Retirer {name(id)}</span>
                </button>
              </li>
            ))}
          </ul>
        )}
        {remaining.length > 0 && (
          <div data-focus={`${ident}-add-person`} className="sm:max-w-sm">
            <SearchableList
              etiquette="Ajouter une personne"
              options={persons(remaining, "Ajouter une personne…")}
              valeur=""
              onChoose={(v) => {
                if (!v) return;
                setIds((x) => [...x, Number(v)]);
                feedback.announce(`${name(Number(v))} sera assignée.`);
              }}
              testId="task-edit-person"
            />
          </div>
        )}
      </fieldset>
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={edit.isPending || undefined} className={primaryClass}>
          {edit.isPending ? "Enregistrement…" : "Enregistrer"}
        </button>
        <button type="button" onClick={onDone} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}

// v1 `promotion`: file the task in a list of a project the person writes in,
// or create a list there. When no task was born yet, the assignee and the due
// date are asked too (never pre-filled: an invented date would be a lie).
function FileForm({ m, a, feedback, onDone }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; onDone: () => void }) {
  const file = useFileTask(m.id);
  const t = m.task_targets ?? { projects: [], lists: [], list_projects: [] };
  const birth = !a.todo;
  const ident = `task-${a.id}-file`;
  const current = a.todo?.list_id && t.lists.some((l) => l.id === a.todo?.list_id) ? String(a.todo.list_id) : String(t.lists[0]?.id ?? "");
  const [list, setList] = useState(current);
  const [fresh, setNew] = useState(t.lists.length === 0);
  const [project, setProject] = useState(String(t.list_projects[0]?.id ?? ""));
  const [listName, setListName] = useState("");
  const [assigned, setAssigned] = useState(a.assignee_ids[0] ? String(a.assignee_ids[0]) : "");
  const [dueDate, setDueDate] = useState("");
  const error = useFieldError();
  const nameField = useRef<HTMLInputElement>(null);
  useEffect(() => {
    if (error.texte) nameField.current?.focus();
  }, [error.texte, error.cle]);

  if (t.lists.length === 0 && t.list_projects.length === 0)
    return (
      <div className="flex flex-col gap-2 rounded-xl bg-fond-vide px-4 py-3">
        <p className="m-0 text-encre-douce">Aucun projet avec des tâches ne t'est accessible.</p>
        <div>
          <button type="button" data-focus={`${a.id}-file-first`} onClick={onDone} className={secondaryClass}>
            Fermer
          </button>
        </div>
      </div>
    );

  const send = (ev: FormEvent) => {
    ev.preventDefault();
    if (file.isPending) return;
    const continuation = {
      assignee_id: assigned ? Number(assigned) : null,
      due_on: dueDate || null,
    };
    let action: FileTask;
    if (fresh) {
      const name = listName.trim();
      if (!name) return error.setText("Donne un nom à la nouvelle liste.");
      action = {
        kind: "new_list",
        actionId: a.id,
        project_id: Number(project),
        name: name,
        ...(birth ? continuation : {}),
      };
    } else if (birth)
      action = {
        kind: "promote",
        actionId: a.id,
        todolist_recording_id: Number(list),
        ...continuation,
      };
    else
      action = {
        kind: "move",
        actionId: a.id,
        todolist_recording_id: Number(list),
      };
    error.setText(null);
    file.mutate(action, {
      onSuccess: () => {
        const either = fresh ? `la nouvelle liste « ${listName.trim()} »` : (t.lists.find((l) => String(l.id) === list)?.label ?? "la liste choisie");
        feedback.announce(`« ${a.body} » est rangée dans ${either}.`);
        onDone();
      },
      onError: (x) => {
        if (x instanceof ApiError && x.code === "name_missing") error.setText("Donne un nom à la nouvelle liste.");
        else feedback.fail(x);
      },
    });
  };

  return (
    <form
      noValidate
      onSubmit={send}
      onKeyDown={(e) => {
        if (e.key === "Escape" && (e.target as HTMLElement).getAttribute("aria-expanded") !== "true") {
          e.preventDefault();
          onDone();
        }
      }}
      aria-label={`${birth ? "En faire une tâche" : "Ranger la tâche"} : « ${a.body} »`}
      className="flex flex-col gap-3 rounded-xl bg-fond-vide px-4 py-3"
      data-testid="task-file-form"
    >
      {a.todo?.location && <p className="m-0 text-sm text-encre-douce">Aujourd'hui dans {a.todo.location}.</p>}
      {t.lists.length > 0 && (
        <fieldset className="m-0 flex min-w-0 flex-wrap items-center gap-x-4 border-0 p-0">
          <legend className="mb-1 p-0 text-sm font-bold text-encre-douce">Où la ranger ?</legend>
          {t.list_projects.length > 0 &&
            [false, true].map((v) => (
              <label key={String(v)} className="inline-flex min-h-11 items-center gap-2 text-[15px] text-encre">
                <input
                  type="radio"
                  name={`${ident}-where`}
                  checked={fresh === v}
                  onChange={() => setNew(v)}
                  data-focus={v ? undefined : `${a.id}-file-first`}
                  className={`h-5 w-5 accent-prune ${focus}`}
                />
                {v ? "Dans une nouvelle liste" : "Dans une liste existante"}
              </label>
            ))}
        </fieldset>
      )}
      {!fresh ? (
        <div className={labelClass}>
          <span aria-hidden="true">Projet et liste</span>
          <div data-focus={t.list_projects.length > 0 ? undefined : `${a.id}-file-first`}>
            <SearchableList
              etiquette="Projet et liste"
              options={t.lists.map((l) => ({
                valeur: String(l.id),
                libelle: l.label,
              }))}
              valeur={list}
              onChoose={setList}
              testId="task-file-list"
            />
          </div>
          <span className="text-xs font-normal text-texte-discret">Seulement les projets auxquels tu as accès.</span>
        </div>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2">
          <div className={labelClass}>
            <span aria-hidden="true">Dans quel projet ?</span>
            <div data-focus={t.lists.length === 0 ? `${a.id}-file-first` : undefined}>
              <SearchableList
                etiquette="Dans quel projet ?"
                options={t.list_projects.map((p) => ({
                  valeur: String(p.id),
                  libelle: p.name,
                }))}
                valeur={project}
                onChoose={setProject}
                testId="task-file-new-project"
              />
            </div>
          </div>
          <div className={labelClass}>
            <label htmlFor={`${ident}-name`}>Nom de la liste</label>
            <input
              id={`${ident}-name`}
              ref={nameField}
              value={listName}
              onChange={(e) => {
                setListName(e.target.value);
                if (error.texte) error.setText(null);
              }}
              placeholder="Ex. : Rentrée 2026"
              autoComplete="off"
              className={fieldClass}
              {...error.props(`${ident}-name`)}
            />
            {error.message(`${ident}-name`)}
          </div>
        </div>
      )}
      {birth && (
        <div className="grid gap-3 sm:grid-cols-2">
          <div className={labelClass}>
            <span aria-hidden="true">Assignée à</span>
            <SearchableList etiquette="Assignée à" options={persons(m.people, "Personne pour l'instant")} valeur={assigned} onChoose={setAssigned} testId="task-file-assignee" />
          </div>
          <label className={labelClass}>
            Pour quand ? (optionnel)
            <input type="date" value={dueDate} onChange={(e) => setDueDate(e.target.value)} className={fieldClass} />
          </label>
        </div>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="submit" aria-disabled={file.isPending || undefined} className={primaryClass}>
          {file.isPending ? "Rangement…" : birth ? "Créer la tâche" : "Ranger ici"}
        </button>
        <button type="button" onClick={onDone} className={secondaryClass}>
          Annuler
        </button>
      </div>
    </form>
  );
}
