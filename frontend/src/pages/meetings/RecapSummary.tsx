import { useId, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useWriteSummary, type MeetingPage, type RecapSummary as Summary } from "../../api/meetings";
import { Button } from "../../ui/Button";
import { CLASSES_FIELD as CLASSES_FIELD_CLASS } from "../../ui/Fields";
import { card as cardClass } from "../academy/AcademyLayout";
import { refusal, type Feedback } from "./Common";

// The minutes' summary (~150 words, Michael 2026-12-16): written each night by a Claude routine outside the app
// (or by Nova with its minutes), read in the Agenda panel above the agenda and at the top of the event page. Anyone
// who writes to the project can correct it here; a corrected summary is signed and the routine leaves it alone.

const MAX = 1500;

export const SUMMARY_LABEL = "text-sur-titre font-black uppercase tracking-sur-titre text-texte-discret";

function Paragraphs({ resume: summary, className = "" }: { resume: Summary; className?: string }) {
  return (
    <div className={`flex flex-col gap-2 ${className}`}>
      {summary.paragraphs.map((p, i) => (
        <p key={i} className="m-0 whitespace-pre-line break-words text-courant leading-relaxed text-encre">
          {p}
        </p>
      ))}
    </div>
  );
}

// The Agenda panel: the summary to read, nothing to edit (the full page has the gesture).
export function PanelSummary({ resume: summary }: { resume: Summary }) {
  return (
    <section aria-labelledby="panneau-resume" className="flex flex-col gap-1.5" data-testid="panneau-resume">
      <h3 id="panneau-resume" className={SUMMARY_LABEL}>
        Résumé du compte rendu
      </h3>
      <div className="rounded-icone bg-canevas px-4 py-3">
        <Paragraphs resume={summary} />
      </div>
    </section>
  );
}

function summaryRefusal(error: unknown): string {
  const code = error instanceof ApiError ? error.code : null;
  if (code === "summary_too_long") return `Le résumé dépasse ${MAX} caractères : vise environ 150 mots.`;
  if (code === "no_minutes") return "Il n'y a plus de compte rendu à résumer.";
  if (code === "read_only_project") return "Tu ne peux que lire ce projet : le résumé ne se corrige pas d'ici.";
  return refusal(error);
}

// The top of the event page: the summary, and « Corriger » for whoever writes to the project.
export function HeaderSummary({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const summary = m.recap_summary ?? null;
  const write = useWriteSummary(m.id);
  const [editing, setEditing] = useState(false);
  const [text, setText] = useState("");
  const [error, setError] = useState<string | null>(null);
  const section = useRef<HTMLElement>(null);
  const field = useId();
  if (!summary) return null;

  const open = () => {
    setText(summary.text);
    setError(null);
    setEditing(true);
  };
  const close = () => {
    setEditing(false);
    setError(null);
    requestAnimationFrame(() => section.current?.querySelector<HTMLButtonElement>("[data-testid=meeting-resume-corriger]")?.focus());
  };
  const save = () => {
    if (text.trim().length > MAX) return setError(`Le résumé dépasse ${MAX} caractères : vise environ 150 mots.`);
    write.mutate(text.trim(), {
      onSuccess: () => {
        feedback.announce(text.trim() ? "Résumé corrigé." : "Résumé effacé : la routine en écrira un nouveau.");
        close();
      },
      onError: (e) => setError(summaryRefusal(e)),
    });
  };
  const words = text.trim() ? text.trim().split(/\s+/).length : 0;

  return (
    <section ref={section} aria-labelledby="meeting-resume" className={`${cardClass} flex flex-col gap-3 px-carte-x py-carte-y`} data-testid="meeting-resume">
      <div className="flex items-center justify-between gap-3">
        <h2 id="meeting-resume" className={SUMMARY_LABEL}>
          Résumé du compte rendu
        </h2>
        {m.can_edit_summary && !editing && (
          <Button onClick={open} data-testid="meeting-resume-corriger">
            Corriger
          </Button>
        )}
      </div>
      {editing ? (
        <form
          className="flex flex-col gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            save();
          }}
        >
          <label htmlFor={field} className="sr-only">
            Résumé du compte rendu
          </label>
          <textarea
            id={field}
            autoFocus
            value={text}
            onChange={(e) => setText(e.target.value)}
            rows={8}
            aria-invalid={error ? true : undefined}
            aria-describedby={`${field}-aide`}
            className={`${CLASSES_FIELD_CLASS} h-auto py-2 leading-relaxed md:h-auto`}
          />
          <p id={`${field}-aide`} className="m-0 text-secondaire text-texte-discret">
            {words} {words > 1 ? "mots" : "mot"}, environ 150 visés. Une ligne vide sépare deux paragraphes. Une fois corrigé, le résumé n'est plus réécrit
            automatiquement ; vide, il le sera la nuit prochaine.
          </p>
          {error && (
            <p role="alert" className="m-0 text-secondaire font-bold text-alerte">
              {error}
            </p>
          )}
          <div className="flex flex-wrap justify-end gap-2">
            <Button onClick={close}>Annuler</Button>
            <Button type="submit" variant="primary" aria-disabled={write.isPending || undefined}>
              Enregistrer
            </Button>
          </div>
        </form>
      ) : (
        <>
          <Paragraphs resume={summary} />
          {summary.by_hand && summary.edited_by && <p className="m-0 text-xs text-texte-discret">Corrigé par {summary.edited_by}</p>}
        </>
      )}
    </section>
  );
}
