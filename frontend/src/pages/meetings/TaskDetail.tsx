import { useEffect, useRef, useState, type FormEvent } from "react";
import { useAddSubtask, useSaveTaskDescription, useToggleSubtask, type MeetingAction, type MeetingPage } from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { completingClasses, useTaskCheckOff } from "../../lib/taskCompletion";
import { RichText } from "../../components/RichText";
import { button as buttonClass, focus } from "../academy/AcademyLayout";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { refusal, type Feedback } from "./Common";

// The detail of a task born from an action (v1 `meeting_actions#detail`, the
// modal of ISC-1056): its description, written in the notes of the task, and its
// subtasks, added and ticked without leaving the meeting. Nothing here exists
// before the task does: an action not yet filed has no detail.

const fieldClass = `min-h-11 w-full min-w-0 rounded-lg border border-filet-champ bg-white px-3 text-[15px] text-encre placeholder:text-texte-discret ${focus}`;

export function TaskDetail({ m, a, feedback, onClose }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; onClose: () => void }) {
  const detail = a.detail;
  const description = useSaveTaskDescription(m.id);
  const add = useAddSubtask(m.id);
  const check = useToggleSubtask(m.id);
  const editor = useRef<EditorHandle>(null);
  const titleField = useRef<HTMLInputElement>(null);
  const [title, setTitle] = useState("");
  const [error, setError, key] = useAlertText();
  const [descriptionError, setDescriptionError, descriptionKey] = useAlertText();
  const id = `task-${a.id}-detail`;
  useEffect(() => editor.current?.focus(), []);
  if (!detail) return null;

  const save = () => {
    if (description.isPending) return;
    description.mutate(
      { actionId: a.id, html: editor.current?.html() ?? "" },
      {
        onSuccess: () => {
          setDescriptionError(null);
          feedback.announce(`La description de « ${a.body} » est enregistrée.`);
        },
        onError: (e) => setDescriptionError(refusal(e)),
      },
    );
  };

  const addition = (e: FormEvent) => {
    e.preventDefault();
    if (add.isPending) return;
    if (!title.trim()) {
      setError("Écris le titre de la sous-tâche.");
      titleField.current?.focus();
      return;
    }
    add.mutate(
      { actionId: a.id, title: title.trim() },
      {
        onSuccess: () => {
          setError(null);
          feedback.announce(`Sous-tâche « ${title.trim()} » ajoutée.`);
          setTitle("");
          titleField.current?.focus();
        },
        onError: (err) => {
          setError(refusal(err));
          titleField.current?.focus();
        },
      },
    );
  };

  return (
    <div
      role="group"
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-4 rounded-xl bg-fond-vide px-4 py-4"
      data-testid="task-detail"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
    >
      <h3 id={`${id}-titre`} className="m-0 text-base font-extrabold text-encre">
        Détail de la tâche : {a.body}
      </h3>
      {a.todo?.location && <p className="m-0 text-sm text-encre-douce">Dans {a.todo.location}.</p>}

      <div className="flex flex-col gap-2">
        <h4 id={`${id}-description`} className="m-0 text-sm font-bold text-encre-douce">
          Description
        </h4>
        <div className="min-w-0">
            <DocumentEditor
            ref={editor}
            id={`${id}-description-input`}
            label="Description de la tâche"
            placeholder="Ce qu'il faut savoir pour faire cette tâche."
            initial={detail.description_html}
            invalid={!!descriptionError}
            describedBy={descriptionError ? `${id}-description-erreur` : undefined}
          />
          </div>
        {descriptionError && (
          <p id={`${id}-description-erreur`} key={descriptionKey} role="alert" className="m-0 text-sm font-bold text-alerte">
            {descriptionError}
          </p>
        )}
        <div>
          <button type="button" aria-disabled={description.isPending || undefined} onClick={save} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            {description.isPending ? "Enregistrement…" : "Enregistrer la description"}
          </button>
        </div>
      </div>

      <div className="flex flex-col gap-2">
        <h4 className="m-0 text-sm font-bold text-encre-douce">Sous-tâches</h4>
        {detail.subtasks.length === 0 ? (
          <p className="m-0 text-sm italic text-texte-discret" data-testid="task-subtasks-empty">
            Pas encore de sous-tâche.
          </p>
        ) : (
          <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="task-subtasks">
            {detail.subtasks.map((s) => (
              <MeetingSubtaskLine
                key={s.id}
                title={s.title}
                completed={s.completed}
                pending={check.isPending}
                onToggle={(onDone, onError) => {
                  if (check.isPending) return;
                  check.mutate(
                    { actionId: a.id, subtaskId: s.id },
                    {
                      onSuccess: () => {
                        onDone();
                        feedback.announce(s.completed ? `« ${s.title} » est rouverte.` : `« ${s.title} » est faite.`);
                      },
                      onError: (e) => {
                        onError();
                        feedback.fail(e);
                      },
                    },
                  );
                }}
              />
            ))}
          </ul>
        )}
        <form onSubmit={addition} noValidate className="flex flex-wrap items-start gap-2">
          <label className="flex min-w-0 flex-1 flex-col gap-1 text-sm font-bold text-encre-douce">
            Nouvelle sous-tâche
            <input
              ref={titleField}
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder="Titre de la sous-tâche"
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? `${id}-sous-erreur` : undefined}
              className={fieldClass}
              data-testid="task-subtask-field"
            />
          </label>
          <button type="submit" aria-disabled={add.isPending || undefined} className={`${buttonClass} mt-6 border border-encre/14 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            Ajouter la sous-tâche
          </button>
        </form>
        {error && (
          <p id={`${id}-sous-erreur`} key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
            {error}
          </p>
        )}
      </div>

      <div>
        <button type="button" data-focus={`${a.id}-detail-close`} onClick={onClose} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          Fermer le détail
        </button>
      </div>
    </div>
  );
}

function MeetingSubtaskLine({
  title,
  completed,
  pending,
  onToggle,
}: {
  title: string;
  completed: boolean;
  pending: boolean;
  onToggle: (onDone: () => void, onError: () => void) => void;
}) {
  const { completing, begin, cancel } = useTaskCheckOff();
  const flourish = completingClasses(completing, false);
  const done = completed || completing;
  const tick = () => {
    if (pending || completing) return;
    if (completed) {
      onToggle(cancel, cancel);
      return;
    }
    begin(() => onToggle(cancel, cancel));
  };
  return (
    <li className={`flex min-w-0 items-center gap-2 ${flourish.row}`}>
      <label className="inline-flex min-h-11 min-w-0 cursor-pointer items-center gap-3">
        <input type="checkbox" checked={done} aria-disabled={pending || completing || undefined} onChange={tick} className={`h-5 w-5 flex-none accent-prune ${focus} ${flourish.box}`} />
        <span className={`min-w-0 break-words ${done ? "text-texte-discret line-through" : "text-encre"} ${flourish.title}`}>{title}</span>
      </label>
    </li>
  );
}

// The same detail for whoever only reads the meeting (v1 opens it to every
// reader): the description and the subtasks with their state, nothing to write.
export function TaskDetailReading({ a, onClose }: { a: MeetingAction; onClose: () => void }) {
  const detail = a.detail;
  const id = `task-${a.id}-detail`;
  if (!detail) return null;
  const empty = !detail.description_html.replace(/<[^>]*>/g, "").trim();
  return (
    <div
      role="group"
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-3 rounded-xl bg-fond-vide px-4 py-4"
      data-testid="task-detail-readonly"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
    >
      <h3 id={`${id}-titre`} className="m-0 text-base font-extrabold text-encre">
        Détail de la tâche : {a.body}
      </h3>
      {a.todo?.location && <p className="m-0 text-sm text-encre-douce">Dans {a.todo.location}.</p>}
      <div className="flex flex-col gap-1">
        <h4 className="m-0 text-sm font-bold text-encre-douce">Description</h4>
        {empty ? <p className="m-0 text-sm italic text-texte-discret">Pas de description.</p> : <RichText html={detail.description_html} level={5} />}
      </div>
      <div className="flex flex-col gap-1">
        <h4 className="m-0 text-sm font-bold text-encre-douce">Sous-tâches</h4>
        {detail.subtasks.length === 0 ? (
          <p className="m-0 text-sm italic text-texte-discret">Pas de sous-tâche.</p>
        ) : (
          <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="task-subtasks-readonly">
            {detail.subtasks.map((s) => (
              <li key={s.id} className={`min-w-0 break-words ${s.completed ? "text-texte-discret line-through" : "text-encre"}`}>
                {s.title}
                <span className="sr-only">{s.completed ? " (faite)" : " (à faire)"}</span>
              </li>
            ))}
          </ul>
        )}
      </div>
      <div>
        <button type="button" data-focus={`${a.id}-detail-close`} onClick={onClose} className={`${buttonClass} border border-encre/14 bg-white text-encre-douce`}>
          Fermer le détail
        </button>
      </div>
    </div>
  );
}
