import { useEffect, useRef, useState } from "react";
import { api } from "../../api/client";
import { useImportWord, useSaveMyNote, type MeetingPage, type WordMode } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { useAlertText } from "../../lib/announce";
import { ContextualHelp } from "../../ui/ContextualHelp";
import { DocumentEditor, type EditorHandle } from "../messaging/RichEditor";
import { button as buttonClass, card as cardClass } from "../academy/AcademyLayout";
import { EmptyState, sectionTitle as sectionTitleClass, refusal, type Feedback } from "./Common";

// The meeting notes, after the v1 `meeting_notes/_section`: « Mes notes », the
// only note I write (saved as I type, like v1, and on demand), then everyone
// else's notes. A note is born at its first write (POST creates or rewrites the
// bearer's own note; someone else's is refused with author_only).

const DELAY = 1200;

// An emptied note still has to travel: the API requires a body.
const body = (html: string) => (html.trim() ? html : "<p></p>");

// Does this note hold words (tags and blanks aside)?
const withText = (html: string) => html.replace(/<[^>]*>/g, "").replace(/&nbsp;/g, " ").trim().length > 0;

type State = "repos" | "modifie" | "envoi" | "enregistre";

export function MeetingNotes({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const other = m.meeting_notes.filter((n) => !n.mine);
  const n = m.meeting_notes.length;
  return (
    <section aria-labelledby="meeting-notes" className="flex flex-col gap-3">
      <div className="flex flex-wrap items-start justify-between gap-x-3 gap-y-2">
        <div className="flex min-w-0 flex-wrap items-baseline gap-x-3">
          <h2 id="meeting-notes" className={sectionTitleClass}>
            Notes de séance
          </h2>
          {n > 0 && <span className="text-sm text-texte-discret">{`${n} ${n > 1 ? "prises de notes" : "prise de notes"}`}</span>}
        </div>
        <ContextualHelp label="À propos des notes de séance">
          Les notes de chaque participant sont visibles par tout le monde. Tes notes ne sont pas privées.
        </ContextualHelp>
      </div>
      {m.can_write && <MyNote m={m} feedback={feedback} />}
      {m.can_write && other.length > 0 && <h3 className="m-0 mt-2 text-h3-carte font-black text-encre">Autres prises de notes</h3>}
      {other.length === 0 ? (
        !m.can_write && <EmptyState>Aucune prise de notes pour l'instant.</EmptyState>
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2" data-testid="meeting-notes-others">
          {other.map((x) => {
            const Title = m.can_write ? "h4" : "h3";
            return (
              <article key={x.id} aria-labelledby={`note-${x.id}`} className={`${cardClass} min-w-0 p-4`}>
                <Title id={`note-${x.id}`} className="m-0 text-h3-carte font-black text-encre">
                  Notes de {x.author}
                </Title>
                <p className="m-0 text-xs text-texte-discret">{x.updated_label}</p>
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
  const editor = useRef<EditorHandle>(null);
  const initial = useRef(m.my_note?.html ?? "");
  // What the server holds, and what the editor holds now.
  const sent = useRef(initial.current);
  const current = useRef(initial.current);
  const inFlight = useRef(false);
  const timer = useRef<number | undefined>(undefined);
  const [state, setState] = useState<State>("repos");
  const [error, setError, key] = useAlertText();
  const importing = useImportWord(m.id);
  const [mode, setMode] = useState<WordMode>("append");
  const [version, setVersion] = useState(0);
  const [warnings, setWarnings] = useState<string[]>([]);
  const fileItem = useRef<HTMLInputElement>(null);
  const [chosen, setChosen] = useState<File | null>(null);
  const [importError, setImportError] = useState(false);
  // As in v1, « à la suite / remplacer » only means something once the note has words.
  const [content, setContent] = useState(withText(initial.current));

  // « Importer depuis Word » (v1 `meeting_notes#import`): the .docx joins my note,
  // after what is written or in its place. What I typed and not yet saved is
  // saved first, so that « à la suite » appends to the page as I see it.
  const importWord = async (file: File) => {
    window.clearTimeout(timer.current);
    setError(null);
    setImportError(false);
    setWarnings([]);
    try {
      if (current.current !== sent.current) {
        await save.mutateAsync(body(current.current));
        sent.current = current.current;
      }
      const r = await importing.mutateAsync({ file, mode });
      const html = r.meeting_note.body_html ?? "";
      initial.current = html;
      sent.current = html;
      current.current = html;
      setVersion((v) => v + 1);
      setContent(withText(html));
      setState("enregistre");
      setWarnings(r.warnings ?? []);
      feedback.announce(mode === "replace" ? "Le document Word remplace tes notes." : "Le document Word est ajouté à la suite de tes notes.");
      fileItem.current?.focus();
    } catch (e) {
      setError(refusal(e));
      setImportError(true);
      fileItem.current?.focus();
    } finally {
      if (fileItem.current) fileItem.current.value = "";
      setChosen(null);
    }
  };

  // The « Importer » button validates the choice; with no file chosen, the field says so.
  const launchImport = () => {
    if (importing.isPending) return;
    if (!chosen) {
      setError("Choisis d'abord un document Word (.docx).");
      setImportError(true);
      fileItem.current?.focus();
      return;
    }
    void importWord(chosen);
  };

  // Leaving the page with unsaved typing: the last words still leave.
  useEffect(
    () => () => {
      window.clearTimeout(timer.current);
      if (current.current !== sent.current)
        void api(`/recordings/${m.id}/meeting_notes`, {
          method: "POST",
          body: { body: body(current.current) },
          keepalive: true,
        }).catch(() => undefined);
    },
    [m.id],
  );

  // Autosave after a pause while typing; a failure is said without moving the caret.
  const send = () => {
    window.clearTimeout(timer.current);
    if (inFlight.current) {
      timer.current = window.setTimeout(() => send(), 300);
      return;
    }
    const html = current.current;
    if (html === sent.current) return;
    inFlight.current = true;
    setState("envoi");
    save.mutate(body(html), {
      onSuccess: () => {
        sent.current = html;
        setError(null);
        setState(current.current === html ? "enregistre" : "modifie");
      },
      onError: (e) => {
        setState("modifie");
        setError(refusal(e) === refusal(null) ? "Ta note n'a pas pu être enregistrée : vérifie ta connexion, la prochaine frappe retentera." : refusal(e));
      },
      onSettled: () => {
        inFlight.current = false;
      },
    });
  };

  const status =
    state === "envoi"
      ? "Enregistrement…"
      : state === "modifie"
        ? "Pas encore enregistré."
        : state === "enregistre"
          ? "Enregistré à l'instant."
          : m.my_note
            ? `Enregistré le ${m.my_note.updated_label}.`
            : "Tape, c'est enregistré tout seul.";

  return (
    <div className="flex flex-col gap-2" data-testid="meeting-note-mine">
      <h3 id="my-note-label" className="m-0 text-h3-carte font-black text-encre">
        Mes notes
      </h3>
      <div className="flex min-h-52 flex-col sm:min-h-64" data-testid="meeting-note-editor">
        <DocumentEditor
          key={version}
          ref={editor}
          id="my-note"
          label="Mes notes"
          labelledBy="my-note-label"
          placeholder="Tes notes de la réunion, visibles par les participants."
          initial={initial.current}
          describedBy={error ? "my-note-status my-note-error" : "my-note-status"}
          onChange={(html) => {
            current.current = html;
            setContent(withText(html));
            setState("modifie");
            window.clearTimeout(timer.current);
            timer.current = window.setTimeout(() => send(), DELAY);
          }}
        />
      </div>
      <details className="m-0 rounded-lg border border-encre/10 px-3 py-2" data-testid="meeting-note-import" open={m.status === "running" || m.status === "ended" || undefined}>
        <summary className="cursor-pointer text-sm font-bold text-encre-douce">Importer depuis Word</summary>
        <fieldset className="m-0 mt-2 flex min-w-0 flex-col gap-2 border-0 p-0">
          <legend className="sr-only">Importer depuis Word</legend>
          {content && (
            <div className="flex flex-wrap items-center gap-x-5 gap-y-1 text-sm text-encre">
              <label className="inline-flex min-h-11 items-center gap-2">
                <input type="radio" name="word-mode" checked={mode === "append"} onChange={() => setMode("append")} className="h-4 w-4 accent-prune" />À la suite de mes notes
              </label>
              <label className="inline-flex min-h-11 items-center gap-2">
                <input type="radio" name="word-mode" checked={mode === "replace"} onChange={() => setMode("replace")} className="h-4 w-4 accent-prune" />
                Remplacer mes notes
              </label>
            </div>
          )}
          <label className="flex min-w-0 flex-col gap-1 text-sm font-bold text-encre-douce">
            Document Word (.docx)
            <input
              ref={fileItem}
              type="file"
              accept=".docx,application/vnd.openxmlformats-officedocument.wordprocessingml.document"
              aria-disabled={importing.isPending || undefined}
              aria-invalid={error && importError ? true : undefined}
              aria-describedby={error && importError ? "my-note-error" : undefined}
              onChange={(e) => {
                if (importing.isPending) return;
                setChosen(e.target.files?.[0] ?? null);
                if (importError) {
                  setError(null);
                  setImportError(false);
                }
              }}
              className="min-h-11 w-full min-w-0 text-sm font-normal text-encre"
              data-testid="meeting-note-import-file"
            />
          </label>
          <button
            type="button"
            aria-disabled={importing.isPending || undefined}
            onClick={launchImport}
            className={`${buttonClass} self-start border border-encre/14 bg-white text-encre aria-disabled:cursor-wait aria-disabled:opacity-70`}
            data-testid="meeting-note-import-submit"
          >
            Importer
          </button>
          {importing.isPending && (
            <p role="status" className="m-0 text-sm text-texte-discret">
              Import en cours…
            </p>
          )}
          {warnings.length > 0 && (
            <ul className="m-0 list-disc pl-5 text-sm text-ton-attention" data-testid="meeting-note-import-warnings">
              {warnings.map((w) => (
                <li key={w}>{w}</li>
              ))}
            </ul>
          )}
        </fieldset>
      </details>
      {error && (
        <p id="my-note-error" key={key} role="alert" className="m-0 text-sm font-bold text-alerte" data-testid="meeting-note-error">
          {error}
        </p>
      )}
      <p id="my-note-status" data-testid="meeting-note-status" className="m-0 text-sm text-texte-discret">
        {status}
      </p>
    </div>
  );
}
