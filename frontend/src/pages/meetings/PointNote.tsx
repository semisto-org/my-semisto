import { useEffect, useRef, useState } from "react";
import { useSavePointNote, type AgendaPoint, type MeetingPage } from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { button as buttonClass } from "../academy/AcademyLayout";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { refusal, type Feedback } from "./Common";

// La note partagée d'un point de l'ordre du jour (v1 `agenda_notes`) : ouverte à
// quiconque écrit au projet, pas seulement aux organisateurs. Ici elle s'écrit
// dans un éditeur, puis « Enregistrer la note » : une réécriture, la dernière
// gagne (la v1 la fusionne en direct entre plusieurs mains, pas cet écran).

const secondaryClass = `${buttonClass} border border-encre/14 bg-white text-encre`;

export function PointNote({ m, point, feedback, onClose }: { m: MeetingPage; point: AgendaPoint; feedback: Feedback; onClose: () => void }) {
  const save = useSavePointNote(m.id);
  const editor = useRef<EditorHandle>(null);
  const [error, setError, key] = useAlertText();
  const [edited, setEdited] = useState(false);
  const id = `point-note-${point.id}`;
  // Opening the note puts the caret in it.
  useEffect(() => editor.current?.focus(), []);

  const submitSave = () => {
    if (save.isPending) return;
    const html = editor.current?.html() ?? "";
    save.mutate(
      { pointId: point.id, html },
      {
        onSuccess: () => {
          setError(null);
          setEdited(false);
          feedback.announce(`La note de « ${point.title} » est enregistrée.`);
          onClose();
        },
        onError: (e) => {
          setError(refusal(e));
        },
      },
    );
  };

  return (
    <div
      className="mt-3 flex flex-col gap-2"
      data-testid="point-note-editor"
      onKeyDown={(e) => {
        if (e.key === "Escape") {
          e.preventDefault();
          onClose();
        }
      }}
    >
      <h4 id={`${id}-label`} className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-texte-discret">
        Note du point
      </h4>
      <div className="min-w-0">
        <DocumentEditor
          ref={editor}
          id={`${id}-input`}
          label={`Note du point « ${point.title} »`}
          placeholder="Ce qui se dit et se décide sur ce point, visible par tous."
          initial={point.note_source ?? ""}
          invalid={!!error}
          describedBy={error ? `${id}-error` : undefined}
          onChange={() => setEdited(true)}
        />
      </div>
      {error && (
        <p id={`${id}-error`} key={key} role="alert" className="m-0 text-sm font-bold text-alerte">
          {error}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" data-focus={`${point.id}-note-save`} aria-disabled={save.isPending || undefined} onClick={submitSave} className={`${buttonClass} bg-encre text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {save.isPending ? "Enregistrement…" : "Enregistrer la note"}
        </button>
        <button type="button" onClick={onClose} className={secondaryClass}>
          {edited ? "Fermer sans enregistrer" : "Fermer"}
        </button>
        <span className="text-sm text-texte-discret">Visible par les participants.</span>
      </div>
    </div>
  );
}
