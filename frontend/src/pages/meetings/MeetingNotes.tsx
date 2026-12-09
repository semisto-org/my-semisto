import { useEffect, useRef, useState } from "react";
import { api } from "../../api/client";
import { useImportWord, useSaveMyNote, type MeetingPage, type WordMode } from "../../api/meetings";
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

// Does this note hold words (tags and blanks aside)?
const avecTexte = (html: string) => html.replace(/<[^>]*>/g, "").replace(/&nbsp;/g, " ").trim().length > 0;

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
  const importer = useImportWord(m.id);
  const [mode, setMode] = useState<WordMode>("append");
  const [version, setVersion] = useState(0);
  const [avertissements, setAvertissements] = useState<string[]>([]);
  const fichier = useRef<HTMLInputElement>(null);
  const [choisi, setChoisi] = useState<File | null>(null);
  const [erreurImport, setErreurImport] = useState(false);
  // As in v1, « à la suite / remplacer » only means something once the note has words.
  const [contenu, setContenu] = useState(avecTexte(initial.current));

  // « Importer depuis Word » (v1 `meeting_notes#import`): the .docx joins my note,
  // after what is written or in its place. What I typed and not yet saved is
  // saved first, so that « à la suite » appends to the page as I see it.
  const importerWord = async (file: File) => {
    window.clearTimeout(timer.current);
    setErreur(null);
    setErreurImport(false);
    setAvertissements([]);
    try {
      if (courant.current !== envoye.current) {
        await save.mutateAsync(corps(courant.current));
        envoye.current = courant.current;
      }
      const r = await importer.mutateAsync({ file, mode });
      const html = r.meeting_note.body_html ?? "";
      initial.current = html;
      envoye.current = html;
      courant.current = html;
      setVersion((v) => v + 1);
      setContenu(avecTexte(html));
      setEtat("enregistre");
      setAvertissements(r.warnings ?? []);
      feedback.announce(mode === "replace" ? "Le document Word remplace tes notes." : "Le document Word est ajouté à la suite de tes notes.");
      fichier.current?.focus();
    } catch (e) {
      setErreur(refusal(e));
      setErreurImport(true);
      fichier.current?.focus();
    } finally {
      if (fichier.current) fichier.current.value = "";
      setChoisi(null);
    }
  };

  // The « Importer » button validates the choice; with no file chosen, the field says so.
  const lancerImport = () => {
    if (importer.isPending) return;
    if (!choisi) {
      setErreur("Choisis d'abord un document Word (.docx).");
      setErreurImport(true);
      fichier.current?.focus();
      return;
    }
    void importerWord(choisi);
  };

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
          key={version}
          ref={editeur}
          id="my-note"
          label="Mes notes"
          labelledBy="my-note-label"
          placeholder="Tes notes de la réunion, visibles par les participants."
          initial={initial.current}
          describedBy={erreur ? "my-note-status my-note-error" : "my-note-status"}
          onChange={(html) => {
            courant.current = html;
            setContenu(avecTexte(html));
            setEtat("modifie");
            window.clearTimeout(timer.current);
            timer.current = window.setTimeout(() => envoyer(false), DELAI);
          }}
        />
      </div>
      <fieldset className="m-0 flex min-w-0 flex-col gap-2 rounded-lg border border-loam-200 px-3 py-2" data-testid="meeting-note-import">
        <legend className="px-1 text-sm font-bold text-loam-700">Importer depuis Word</legend>
        {contenu && (
          <div className="flex flex-wrap items-center gap-x-5 gap-y-1 text-sm text-loam-800">
            <label className="inline-flex min-h-11 items-center gap-2">
              <input type="radio" name="word-mode" checked={mode === "append"} onChange={() => setMode("append")} className="h-4 w-4 accent-brand-600" />À la suite de mes notes
            </label>
            <label className="inline-flex min-h-11 items-center gap-2">
              <input type="radio" name="word-mode" checked={mode === "replace"} onChange={() => setMode("replace")} className="h-4 w-4 accent-brand-600" />
              Remplacer mes notes
            </label>
          </div>
        )}
        <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-loam-700">
          Document Word (.docx)
          <input
            ref={fichier}
            type="file"
            accept=".docx,application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            aria-disabled={importer.isPending || undefined}
            aria-invalid={erreur && erreurImport ? true : undefined}
            aria-describedby={erreur && erreurImport ? "my-note-error" : undefined}
            onChange={(e) => {
              if (importer.isPending) return;
              setChoisi(e.target.files?.[0] ?? null);
              if (erreurImport) {
                setErreur(null);
                setErreurImport(false);
              }
            }}
            className="min-h-11 w-full min-w-0 text-sm font-normal text-loam-800"
            data-testid="meeting-note-import-file"
          />
        </label>
        <button
          type="button"
          aria-disabled={importer.isPending || undefined}
          onClick={lancerImport}
          className={`${bouton} self-start border border-loam-900/15 bg-white text-loam-800 aria-disabled:cursor-wait aria-disabled:opacity-70`}
          data-testid="meeting-note-import-submit"
        >
          Importer
        </button>
        {importer.isPending && (
          <p role="status" className="m-0 text-sm text-loam-600">
            Import en cours…
          </p>
        )}
        {avertissements.length > 0 && (
          <ul className="m-0 list-disc pl-5 text-sm text-humus-700" data-testid="meeting-note-import-warnings">
            {avertissements.map((w) => (
              <li key={w}>{w}</li>
            ))}
          </ul>
        )}
      </fieldset>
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
