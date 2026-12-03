import { useEffect, useRef, useState } from "react";
import { api } from "../../api/client";
import { useSaveMyNote, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { useAlertText } from "../../lib/announce";
import { EditeurRiche, type EditeurHandle } from "../messagerie/EditeurRiche";
import { bouton, carte } from "../academy/CadreAcademy";
import { refusal, type Feedback } from "./Common";

// The meeting notes, after the v1 `meeting_notes/_section`: « Mes notes », the
// only note I write (saved as I type, like v1, and on demand), then everyone
// else's notes. A note is born at its first write (POST creates or rewrites the
// bearer's own note; someone else's is refused with author_only).

const DELAI = 1200;

// An emptied note still has to travel: the API requires a body.
const corps = (html: string) => (html.trim() ? html : "<p></p>");

type Etat = "repos" | "modifie" | "envoi" | "enregistre";

export function MeetingNotes({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const autres = m.meeting_notes.filter((n) => !n.mine);
  const n = m.meeting_notes.length;
  return (
    <section aria-labelledby="meeting-notes" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-baseline gap-x-3">
        <h2 id="meeting-notes" className="m-0 text-xl font-extrabold text-loam-800">
          Notes de séance
        </h2>
        {n > 0 && <span className="text-sm text-loam-600">{`${n} ${n > 1 ? "prises de notes" : "prise de notes"}`}</span>}
      </div>
      {m.can_write && <MyNote m={m} feedback={feedback} />}
      {m.can_write && autres.length > 0 && <h3 className="m-0 mt-2 text-base font-extrabold text-loam-800">Autres prises de notes</h3>}
      {autres.length === 0 ? (
        !m.can_write && <p className="m-0 italic text-loam-600">Rien encore.</p>
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2" data-testid="meeting-notes-others">
          {autres.map((x) => {
            const Titre = m.can_write ? "h4" : "h3";
            return (
              <article key={x.id} aria-labelledby={`note-${x.id}`} className={`${carte} min-w-0 p-4`}>
                <Titre id={`note-${x.id}`} className="m-0 text-base font-extrabold text-loam-800">
                  Notes de {x.author}
                </Titre>
                <p className="m-0 text-xs text-loam-600">{x.updated_label}</p>
                <RichText html={x.html} level={m.can_write ? 5 : 4} className="mt-2" />
              </article>
            );
          })}
        </div>
      )}
    </section>
  );
}

function MyNote({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const save = useSaveMyNote(m.id);
  const editeur = useRef<EditeurHandle>(null);
  const initial = useRef(m.my_note?.html ?? "");
  // What the server holds, and what the editor holds now.
  const envoye = useRef(initial.current);
  const courant = useRef(initial.current);
  const enVol = useRef(false);
  const timer = useRef<number | undefined>(undefined);
  const [etat, setEtat] = useState<Etat>("repos");
  const [erreur, setErreur, cle] = useAlertText();

  // Leaving the page with unsaved typing: the last words still leave.
  useEffect(
    () => () => {
      window.clearTimeout(timer.current);
      if (courant.current !== envoye.current)
        void api(`/recordings/${m.id}/meeting_notes`, {
          method: "POST",
          body: { body: corps(courant.current) },
          keepalive: true,
        }).catch(() => undefined);
    },
    [m.id],
  );

  // `manuel`: the button was pressed. Its outcome is announced and a refusal
  // takes the focus; while typing, a failure is said without moving the caret.
  const envoyer = (manuel: boolean) => {
    window.clearTimeout(timer.current);
    if (enVol.current) {
      timer.current = window.setTimeout(() => envoyer(manuel), 300);
      return;
    }
    const html = courant.current;
    if (!manuel && html === envoye.current) return;
    enVol.current = true;
    setEtat("envoi");
    save.mutate(corps(html), {
      onSuccess: () => {
        envoye.current = html;
        setErreur(null);
        setEtat(courant.current === html ? "enregistre" : "modifie");
        if (manuel) feedback.announce("Tes notes sont enregistrées.");
      },
      onError: (e) => {
        setEtat("modifie");
        if (manuel) feedback.fail(e);
        else setErreur(refusal(e) === refusal(null) ? "Ta note n'a pas pu être enregistrée : vérifie ta connexion, la prochaine frappe retentera." : refusal(e));
      },
      onSettled: () => {
        enVol.current = false;
      },
    });
  };

  const statut =
    etat === "envoi"
      ? "Enregistrement…"
      : etat === "modifie"
        ? "Pas encore enregistré."
        : etat === "enregistre"
          ? "Enregistré à l'instant."
          : m.my_note
            ? `Enregistré le ${m.my_note.updated_label}.`
            : "Tape, c'est enregistré tout seul.";

  return (
    <div className="flex flex-col gap-2" data-testid="meeting-note-mine">
      <h3 id="my-note-label" className="m-0 text-base font-extrabold text-loam-800">
        Mes notes
      </h3>
      <div className="min-w-0 rounded-lg border border-loam-300 bg-white">
        <EditeurRiche
          ref={editeur}
          id="my-note"
          label="Mes notes"
          labelledBy="my-note-label"
          placeholder="Tes notes de la réunion, visibles par les participants."
          initial={initial.current}
          describedBy={erreur ? "my-note-status my-note-error" : "my-note-status"}
          onChange={(html) => {
            courant.current = html;
            setEtat("modifie");
            window.clearTimeout(timer.current);
            timer.current = window.setTimeout(() => envoyer(false), DELAI);
          }}
        />
      </div>
      {erreur && (
        <p id="my-note-error" key={cle} role="alert" className="m-0 text-sm font-bold text-danger-700" data-testid="meeting-note-error">
          {erreur}
        </p>
      )}
      <div className="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 text-sm text-loam-600">
        <span id="my-note-status" data-testid="meeting-note-status">
          {statut} Visible par les participants.
        </span>
        <button
          type="button"
          data-focus="my-note-save"
          aria-disabled={etat === "envoi" || undefined}
          onClick={() => (etat === "envoi" ? undefined : envoyer(true))}
          className={`${bouton} border border-loam-900/15 bg-white text-loam-800 aria-disabled:cursor-wait aria-disabled:opacity-70`}
        >
          Enregistrer maintenant
        </button>
      </div>
    </div>
  );
}
