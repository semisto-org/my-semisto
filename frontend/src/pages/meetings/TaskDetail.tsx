import { useEffect, useRef, useState, type FormEvent } from "react";
import { useAddSubtask, useSaveTaskDescription, useToggleSubtask, type MeetingAction, type MeetingPage } from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { RichText } from "../../components/RichText";
import { bouton, focus } from "../academy/CadreAcademy";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { refusal, type Feedback } from "./Common";

// The detail of a task born from an action (v1 `meeting_actions#detail`, the
// modal of ISC-1056): its description, written in the notes of the task, and its
// subtasks, added and ticked without leaving the meeting. Nothing here exists
// before the task does: an action not yet filed has no detail.

const champ = `min-h-11 w-full min-w-0 rounded-lg border border-loam-400 bg-white px-3 text-[15px] text-loam-900 placeholder:text-loam-500 ${focus}`;

export function TaskDetail({ m, a, feedback, onClose }: { m: MeetingPage; a: MeetingAction; feedback: Feedback; onClose: () => void }) {
  const detail = a.detail;
  const description = useSaveTaskDescription(m.id);
  const ajouter = useAddSubtask(m.id);
  const cocher = useToggleSubtask(m.id);
  const editeur = useRef<EditeurHandle>(null);
  const champTitre = useRef<HTMLInputElement>(null);
  const [titre, setTitre] = useState("");
  const [erreur, setErreur, cle] = useAlertText();
  const [erreurDescription, setErreurDescription, cleDescription] = useAlertText();
  const id = `task-${a.id}-detail`;
  useEffect(() => editeur.current?.focus(), []);
  if (!detail) return null;

  const enregistrer = () => {
    if (description.isPending) return;
    description.mutate(
      { actionId: a.id, html: editeur.current?.html() ?? "" },
      {
        onSuccess: () => {
          setErreurDescription(null);
          feedback.announce(`La description de « ${a.body} » est enregistrée.`);
        },
        onError: (e) => setErreurDescription(refusal(e)),
      },
    );
  };

  const ajout = (e: FormEvent) => {
    e.preventDefault();
    if (ajouter.isPending) return;
    if (!titre.trim()) {
      setErreur("Écris le titre de la sous-tâche.");
      champTitre.current?.focus();
      return;
    }
    ajouter.mutate(
      { actionId: a.id, title: titre.trim() },
      {
        onSuccess: () => {
          setErreur(null);
          feedback.announce(`Sous-tâche « ${titre.trim()} » ajoutée.`);
          setTitre("");
          champTitre.current?.focus();
        },
        onError: (err) => {
          setErreur(refusal(err));
          champTitre.current?.focus();
        },
      },
    );
  };

  return (
    <div
      role="group"
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-4 rounded-xl bg-loam-50 px-4 py-4"
      data-testid="task-detail"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
    >
      <h3 id={`${id}-titre`} className="m-0 text-base font-extrabold text-loam-900">
        Détail de la tâche : {a.body}
      </h3>
      {a.todo?.location && <p className="m-0 text-sm text-loam-700">Dans {a.todo.location}.</p>}

      <div className="flex flex-col gap-2">
        <h4 id={`${id}-description`} className="m-0 text-sm font-bold text-loam-700">
          Description
        </h4>
        <div className="min-w-0 rounded-lg border border-loam-300 bg-white">
          <EditeurRiche
            ref={editeur}
            id={`${id}-description-input`}
            label="Description de la tâche"
            placeholder="Ce qu'il faut savoir pour faire cette tâche."
            initial={detail.description_html}
            invalid={!!erreurDescription}
            describedBy={erreurDescription ? `${id}-description-erreur` : undefined}
          />
        </div>
        {erreurDescription && (
          <p id={`${id}-description-erreur`} key={cleDescription} role="alert" className="m-0 text-sm font-bold text-danger-700">
            {erreurDescription}
          </p>
        )}
        <div>
          <button type="button" aria-disabled={description.isPending || undefined} onClick={enregistrer} className={`${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            {description.isPending ? "Enregistrement…" : "Enregistrer la description"}
          </button>
        </div>
      </div>

      <div className="flex flex-col gap-2">
        <h4 className="m-0 text-sm font-bold text-loam-700">Sous-tâches</h4>
        {detail.subtasks.length === 0 ? (
          <p className="m-0 text-sm italic text-loam-600" data-testid="task-subtasks-empty">
            Pas encore de sous-tâche.
          </p>
        ) : (
          <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="task-subtasks">
            {detail.subtasks.map((s) => (
              <li key={s.id} className="flex min-w-0 items-center gap-2">
                <label className="inline-flex min-h-11 min-w-0 cursor-pointer items-center gap-3">
                  <input
                    type="checkbox"
                    checked={s.completed}
                    aria-disabled={cocher.isPending || undefined}
                    onChange={() => {
                      if (cocher.isPending) return;
                      cocher.mutate(
                        { actionId: a.id, subtaskId: s.id },
                        { onSuccess: () => feedback.announce(s.completed ? `« ${s.title} » est rouverte.` : `« ${s.title} » est faite.`), onError: feedback.fail },
                      );
                    }}
                    className={`h-5 w-5 flex-none accent-brand-600 ${focus}`}
                  />
                  <span className={`min-w-0 break-words ${s.completed ? "text-loam-600 line-through" : "text-loam-900"}`}>{s.title}</span>
                </label>
              </li>
            ))}
          </ul>
        )}
        <form onSubmit={ajout} noValidate className="flex flex-wrap items-start gap-2">
          <label className="flex min-w-0 flex-1 flex-col gap-1 text-sm font-bold text-loam-700">
            Nouvelle sous-tâche
            <input
              ref={champTitre}
              value={titre}
              onChange={(e) => setTitre(e.target.value)}
              placeholder="Titre de la sous-tâche"
              aria-invalid={erreur ? true : undefined}
              aria-describedby={erreur ? `${id}-sous-erreur` : undefined}
              className={champ}
              data-testid="task-subtask-field"
            />
          </label>
          <button type="submit" aria-disabled={ajouter.isPending || undefined} className={`${bouton} mt-6 border border-loam-900/15 bg-white text-loam-800 aria-disabled:cursor-wait aria-disabled:opacity-70`}>
            Ajouter la sous-tâche
          </button>
        </form>
        {erreur && (
          <p id={`${id}-sous-erreur`} key={cle} role="alert" className="m-0 text-sm font-bold text-danger-700">
            {erreur}
          </p>
        )}
      </div>

      <div>
        <button type="button" data-focus={`${a.id}-detail-close`} onClick={onClose} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
          Fermer le détail
        </button>
      </div>
    </div>
  );
}

// The same detail for whoever only reads the meeting (v1 opens it to every
// reader): the description and the subtasks with their state, nothing to write.
export function TaskDetailLecture({ a, onClose }: { a: MeetingAction; onClose: () => void }) {
  const detail = a.detail;
  const id = `task-${a.id}-detail`;
  if (!detail) return null;
  const vide = !detail.description_html.replace(/<[^>]*>/g, "").trim();
  return (
    <div
      role="group"
      aria-labelledby={`${id}-titre`}
      className="flex flex-col gap-3 rounded-xl bg-loam-50 px-4 py-4"
      data-testid="task-detail-readonly"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
    >
      <h3 id={`${id}-titre`} className="m-0 text-base font-extrabold text-loam-900">
        Détail de la tâche : {a.body}
      </h3>
      {a.todo?.location && <p className="m-0 text-sm text-loam-700">Dans {a.todo.location}.</p>}
      <div className="flex flex-col gap-1">
        <h4 className="m-0 text-sm font-bold text-loam-700">Description</h4>
        {vide ? <p className="m-0 text-sm italic text-loam-600">Pas de description.</p> : <RichText html={detail.description_html} level={5} />}
      </div>
      <div className="flex flex-col gap-1">
        <h4 className="m-0 text-sm font-bold text-loam-700">Sous-tâches</h4>
        {detail.subtasks.length === 0 ? (
          <p className="m-0 text-sm italic text-loam-600">Pas de sous-tâche.</p>
        ) : (
          <ul className="m-0 flex list-none flex-col gap-1 p-0" data-testid="task-subtasks-readonly">
            {detail.subtasks.map((s) => (
              <li key={s.id} className={`min-w-0 break-words ${s.completed ? "text-loam-600 line-through" : "text-loam-900"}`}>
                {s.title}
                <span className="sr-only">{s.completed ? " (faite)" : " (à faire)"}</span>
              </li>
            ))}
          </ul>
        )}
      </div>
      <div>
        <button type="button" data-focus={`${a.id}-detail-close`} onClick={onClose} className={`${bouton} border border-loam-900/15 bg-white text-loam-700`}>
          Fermer le détail
        </button>
      </div>
    </div>
  );
}
