import { useEffect, useRef, useState } from "react";
import { useSavePointNote, type AgendaPoint, type MeetingPage } from "../../api/meetings";
import { useAlertText } from "../../lib/announce";
import { bouton } from "../academy/CadreAcademy";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { refusal, type Feedback } from "./Common";

// La note partagée d'un point de l'ordre du jour (v1 `agenda_notes`) : ouverte à
// quiconque écrit au projet, pas seulement aux organisateurs. Ici elle s'écrit
// dans un éditeur, puis « Enregistrer la note » : une réécriture, la dernière
// gagne (la v1 la fusionne en direct entre plusieurs mains, pas cet écran).

const secondaire = `${bouton} border border-loam-900/15 bg-white text-loam-800`;

export function PointNote({ m, point, feedback, onClose }: { m: MeetingPage; point: AgendaPoint; feedback: Feedback; onClose: () => void }) {
  const save = useSavePointNote(m.id);
  const editeur = useRef<EditeurHandle>(null);
  const [erreur, setErreur, cle] = useAlertText();
  const [modifie, setModifie] = useState(false);
  const id = `point-note-${point.id}`;
  // Opening the note puts the caret in it.
  useEffect(() => editeur.current?.focus(), []);

  const enregistrer = () => {
    if (save.isPending) return;
    const html = editeur.current?.html() ?? "";
    save.mutate(
      { pointId: point.id, html },
      {
        onSuccess: () => {
          setErreur(null);
          setModifie(false);
          feedback.announce(`La note de « ${point.title} » est enregistrée.`);
          onClose();
        },
        onError: (e) => {
          setErreur(refusal(e));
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
      <h4 id={`${id}-label`} className="m-0 text-xs font-bold uppercase tracking-[0.1em] text-loam-600">
        Note du point
      </h4>
      <div className="min-w-0 rounded-lg border border-loam-300 bg-white">
        <EditeurRiche
          ref={editeur}
          id={`${id}-input`}
          label={`Note du point « ${point.title} »`}
          placeholder="Ce qui se dit et se décide sur ce point, visible par tous."
          initial={point.note_source ?? ""}
          invalid={!!erreur}
          describedBy={erreur ? `${id}-error` : undefined}
          onChange={() => setModifie(true)}
        />
      </div>
      {erreur && (
        <p id={`${id}-error`} key={cle} role="alert" className="m-0 text-sm font-bold text-danger-700">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap items-center gap-2">
        <button type="button" data-focus={`${point.id}-note-save`} aria-disabled={save.isPending || undefined} onClick={enregistrer} className={`${bouton} bg-brand-600 text-white aria-disabled:cursor-wait aria-disabled:opacity-70`}>
          {save.isPending ? "Enregistrement…" : "Enregistrer la note"}
        </button>
        <button type="button" onClick={onClose} className={secondaire}>
          {modifie ? "Fermer sans enregistrer" : "Fermer"}
        </button>
        <span className="text-sm text-loam-600">Visible par les participants.</span>
      </div>
    </div>
  );
}
