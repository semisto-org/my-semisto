import { useEffect, useId, useRef, useState } from "react";
import { useAnnouncer } from "../../lib/announce";
import type { VoiceNote } from "../../api/messaging";
import { VoiceNoteReader, ComposerNote, pendingNote, useVoiceNote, type Note } from "../messaging/Records";
import { focus } from "./editing";

// La note vocale du CORPS d'un message ou d'un document (v1 `shared/_voice_recorder`
// dans messages/new|edit et documents/new|edit) : enregistrer, réécouter, retirer.
// Les composants sont ceux de la note d'un commentaire (`useVoiceNote`,
// `ComposerNote`). À la correction, la note déjà posée se réécoute, se remplace
// (en enregistrant une nouvelle) ou se retire (case « Retirer » de la v1).

const buttonClass = `inline-flex min-h-11 items-center justify-center gap-2 rounded-full bg-white px-4 text-[15px] font-bold text-encre ring-1 ring-inset ring-encre/14 ${focus}`;
const subtleClass = `inline-flex min-h-11 items-center rounded-lg px-2 text-[15px] text-encre-douce underline ${focus}`;

export type BodyNote = {
  note: Note;
  // Ce que le formulaire envoie : la nouvelle note, ou la demande de retirer l'actuelle.
  signedId: string | null;
  retirer: boolean;
  // Ce qui empêche d'envoyer (enregistrement en cours, note pas partie), dit en clair.
  attente: string | null;
  annonce: string;
};

export function useBodyNote(
  hubId: number,
  de: "message" | "document",
): BodyNote & { setRemove: (v: boolean) => void; say: (m: string) => void; refus: { texte: string; n: number } | null; setRefusal: (t: string | null) => void } {
  const [announcement, say] = useAnnouncer();
  const note = useVoiceNote(hubId, say, de);
  const [remove, setRemove] = useState(false);
  // Le refus du serveur sur la note : dit sur son champ ; `n` change à chaque refus.
  const [refusal, setStateRefusal] = useState<{ texte: string; n: number } | null>(null);
  const setRefusal = (text: string | null) => setStateRefusal((r) => (text ? { texte: text, n: (r?.n ?? 0) + 1 } : null));
  return { note, signedId: note.signedId, retirer: remove && !note.signedId, attente: pendingNote(note), annonce: announcement, setRemove, say, refus: refusal, setRefusal };
}

export function VoiceNoteField({
  etat: state,
  existing,
  genre: kind,
  publicationSingle = false,
}: {
  etat: ReturnType<typeof useBodyNote>;
  // La note déjà posée sur le message ou le document, à la correction.
  existing?: VoiceNote | null;
  genre: "message" | "document";
  // Un brouillon ne garde pas la note : elle part avec « Publier ».
  publicationSingle?: boolean;
}) {
  const { note } = state;
  const guard = existing && !state.retirer;
  // Chaque bascule démonte le bouton cliqué : le focus passe à celui qui apparaît.
  const removeButton = useRef<HTMLButtonElement>(null);
  const keepButton = useRef<HTMLButtonElement>(null);
  const hasToggle = useRef(false);
  useEffect(() => {
    if (!hasToggle.current) return;
    hasToggle.current = false;
    (state.retirer ? keepButton : removeButton).current?.focus();
  }, [state.retirer]);
  const canSave = note.possible && note.etat === "repos";
  const noteError = useRef<HTMLParagraphElement>(null);
  const errorId = useId();
  // Un refus du serveur sur la note prend le focus, comme l'erreur d'un champ.
  useEffect(() => {
    if (state.refus) noteError.current?.focus();
  }, [state.refus]);
  return (
    <section aria-label="Note vocale" aria-describedby={state.refus ? errorId : undefined} className="flex flex-col gap-2">
      <div role="status" className="sr-only">
        {state.annonce}
      </div>
      {existing && (
        <div className="flex flex-wrap items-center gap-2">
          {guard ? (
            <>
              <VoiceNoteReader note={existing} />
              <button
                ref={removeButton}
                type="button"
                onClick={() => {
                  hasToggle.current = true;
                  state.setRemove(true);
                  state.say(`La note vocale sera retirée du ${kind} à l'enregistrement.`);
                }}
                className={subtleClass}
              >
                Retirer la note actuelle
              </button>
            </>
          ) : (
            <p className="m-0 flex flex-wrap items-center gap-2 text-sm text-encre-douce">
              La note actuelle sera retirée à l'enregistrement.
              <button
                ref={keepButton}
                type="button"
                onClick={() => {
                  hasToggle.current = true;
                  state.setRemove(false);
                  state.say("Retrait annulé : la note actuelle est gardée.");
                }}
                className={subtleClass}
              >
                Garder la note
              </button>
            </p>
          )}
        </div>
      )}
      <ComposerNote note={note} />
      {canSave && (
        <div>
          <button ref={note.refs.microphone} type="button" onClick={() => void note.start()} className={buttonClass}>
            <span aria-hidden="true">🎙</span>
            {existing || note.url ? "Enregistrer une nouvelle note vocale" : "Enregistrer une note vocale"}
          </button>
        </div>
      )}
      {state.refus && (
        <p ref={noteError} id={errorId} role="alert" tabIndex={-1} className="m-0 rounded-lg text-sm font-semibold text-alerte outline-none focus-visible:outline-2 focus-visible:outline-prune">
          {state.refus.texte}
        </p>
      )}
      {publicationSingle && (note.etat === "prete" || note.etat === "envoi") && (
        <p className="m-0 text-sm text-texte-discret">Une note vocale ne se garde pas dans un brouillon : elle part avec « Publier ».</p>
      )}
    </section>
  );
}
