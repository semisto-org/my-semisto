import { useState } from "react";
import { useAnnouncer } from "../../lib/announce";
import type { NoteVocale } from "../../api/messagerie";
import { LecteurNoteVocale, NoteDuComposer, noteEnAttente, useNoteVocale, type Note } from "../messagerie/Pieces";
import { focus } from "./ecriture";

// La note vocale du CORPS d'un message ou d'un document (v1 `shared/_voice_recorder`
// dans messages/new|edit et documents/new|edit) : enregistrer, réécouter, retirer.
// Les composants sont ceux de la note d'un commentaire (`useNoteVocale`,
// `NoteDuComposer`). À la correction, la note déjà posée se réécoute, se remplace
// (en enregistrant une nouvelle) ou se retire (case « Retirer » de la v1).

const bouton = `inline-flex min-h-11 items-center justify-center gap-2 rounded-lg bg-white px-4 text-[15px] font-bold text-loam-800 ring-1 ring-inset ring-loam-300 ${focus}`;
const discret = `inline-flex min-h-11 items-center rounded-lg px-2 text-[15px] text-loam-700 underline ${focus}`;

export type NoteDuCorps = {
  note: Note;
  // Ce que le formulaire envoie : la nouvelle note, ou la demande de retirer l'actuelle.
  signedId: string | null;
  retirer: boolean;
  // Ce qui empêche d'envoyer (enregistrement en cours, note pas partie), dit en clair.
  attente: string | null;
  annonce: string;
};

export function useNoteDuCorps(hubId: number, de: "message" | "document"): NoteDuCorps & { setRetirer: (v: boolean) => void; dire: (m: string) => void } {
  const [annonce, dire] = useAnnouncer();
  const note = useNoteVocale(hubId, dire, de);
  const [retirer, setRetirer] = useState(false);
  return { note, signedId: note.signedId, retirer: retirer && !note.signedId, attente: noteEnAttente(note), annonce, setRetirer, dire };
}

export function ChampNoteVocale({
  etat,
  existante,
  genre,
  publicationSeule = false,
}: {
  etat: ReturnType<typeof useNoteDuCorps>;
  // La note déjà posée sur le message ou le document, à la correction.
  existante?: NoteVocale | null;
  genre: "message" | "document";
  // Un brouillon ne garde pas la note : elle part avec « Publier ».
  publicationSeule?: boolean;
}) {
  const { note } = etat;
  const garde = existante && !etat.retirer;
  const peutEnregistrer = note.possible && note.etat === "repos";
  return (
    <section aria-label="Note vocale" className="flex flex-col gap-2">
      <div role="status" className="sr-only">
        {etat.annonce}
      </div>
      {existante && (
        <div className="flex flex-wrap items-center gap-2">
          {garde ? (
            <>
              <LecteurNoteVocale note={existante} />
              <button
                type="button"
                onClick={() => {
                  etat.setRetirer(true);
                  etat.dire(`La note vocale sera retirée du ${genre} à l'enregistrement.`);
                }}
                className={discret}
              >
                Retirer la note actuelle
              </button>
            </>
          ) : (
            <p className="m-0 flex flex-wrap items-center gap-2 text-sm text-loam-700">
              La note actuelle sera retirée à l'enregistrement.
              <button
                type="button"
                onClick={() => {
                  etat.setRetirer(false);
                  etat.dire("Retrait annulé : la note actuelle est gardée.");
                }}
                className={discret}
              >
                Garder la note
              </button>
            </p>
          )}
        </div>
      )}
      <NoteDuComposer note={note} />
      {peutEnregistrer && (
        <div>
          <button ref={note.refs.micro} type="button" onClick={() => void note.demarrer()} className={bouton}>
            <span aria-hidden="true">🎙</span>
            {existante || note.url ? "Enregistrer une nouvelle note vocale" : "Enregistrer une note vocale"}
          </button>
        </div>
      )}
      {publicationSeule && (note.etat === "prete" || note.etat === "envoi") && (
        <p className="m-0 text-sm text-loam-600">Une note vocale ne se garde pas dans un brouillon : elle part avec « Publier ».</p>
      )}
    </section>
  );
}
