import { useId, useRef, useState } from "react";
import { ApiError } from "../../api/client";
import { useWriteSummary, type MeetingPage, type RecapSummary as Resume } from "../../api/meetings";
import { Button } from "../../ui/Button";
import { CLASSES_CHAMP } from "../../ui/Champs";
import { carte } from "../academy/CadreAcademy";
import { refusal, type Feedback } from "./Common";

// The minutes' summary (~150 words, Michael 2026-12-16): written each night by a Claude routine outside the app
// (or by Nova with its minutes), read in the Agenda panel above the agenda and at the top of the event page. Anyone
// who writes to the project can correct it here; a corrected summary is signed and the routine leaves it alone.

const MAX = 1500;

export const ETIQUETTE_RESUME = "text-sur-titre font-black uppercase tracking-sur-titre text-texte-discret";

function Paragraphes({ resume, className = "" }: { resume: Resume; className?: string }) {
  return (
    <div className={`flex flex-col gap-2 ${className}`}>
      {resume.paragraphs.map((p, i) => (
        <p key={i} className="m-0 whitespace-pre-line break-words text-courant leading-relaxed text-encre">
          {p}
        </p>
      ))}
    </div>
  );
}

// The Agenda panel: the summary to read, nothing to edit (the full page has the gesture).
export function ResumePanneau({ resume }: { resume: Resume }) {
  return (
    <section aria-labelledby="panneau-resume" className="flex flex-col gap-1.5" data-testid="panneau-resume">
      <h3 id="panneau-resume" className={ETIQUETTE_RESUME}>
        Résumé du compte rendu
      </h3>
      <div className="rounded-icone bg-canevas px-4 py-3">
        <Paragraphes resume={resume} />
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
export function ResumeEnTete({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const resume = m.recap_summary ?? null;
  const ecrire = useWriteSummary(m.id);
  const [edition, setEdition] = useState(false);
  const [texte, setTexte] = useState("");
  const [erreur, setErreur] = useState<string | null>(null);
  const section = useRef<HTMLElement>(null);
  const champ = useId();
  if (!resume) return null;

  const ouvrir = () => {
    setTexte(resume.text);
    setErreur(null);
    setEdition(true);
  };
  const fermer = () => {
    setEdition(false);
    setErreur(null);
    requestAnimationFrame(() => section.current?.querySelector<HTMLButtonElement>("[data-testid=meeting-resume-corriger]")?.focus());
  };
  const enregistrer = () => {
    if (texte.trim().length > MAX) return setErreur(`Le résumé dépasse ${MAX} caractères : vise environ 150 mots.`);
    ecrire.mutate(texte.trim(), {
      onSuccess: () => {
        feedback.announce(texte.trim() ? "Résumé corrigé." : "Résumé effacé : la routine en écrira un nouveau.");
        fermer();
      },
      onError: (e) => setErreur(summaryRefusal(e)),
    });
  };
  const mots = texte.trim() ? texte.trim().split(/\s+/).length : 0;

  return (
    <section ref={section} aria-labelledby="meeting-resume" className={`${carte} flex flex-col gap-3 px-carte-x py-carte-y`} data-testid="meeting-resume">
      <div className="flex items-center justify-between gap-3">
        <h2 id="meeting-resume" className={ETIQUETTE_RESUME}>
          Résumé du compte rendu
        </h2>
        {m.can_edit_summary && !edition && (
          <Button onClick={ouvrir} data-testid="meeting-resume-corriger">
            Corriger
          </Button>
        )}
      </div>
      {edition ? (
        <form
          className="flex flex-col gap-2"
          onSubmit={(e) => {
            e.preventDefault();
            enregistrer();
          }}
        >
          <label htmlFor={champ} className="sr-only">
            Résumé du compte rendu
          </label>
          <textarea
            id={champ}
            autoFocus
            value={texte}
            onChange={(e) => setTexte(e.target.value)}
            rows={8}
            aria-invalid={erreur ? true : undefined}
            aria-describedby={`${champ}-aide`}
            className={`${CLASSES_CHAMP} h-auto py-2 leading-relaxed md:h-auto`}
          />
          <p id={`${champ}-aide`} className="m-0 text-secondaire text-texte-discret">
            {mots} {mots > 1 ? "mots" : "mot"}, environ 150 visés. Une ligne vide sépare deux paragraphes. Une fois corrigé, le résumé n'est plus réécrit
            automatiquement ; vide, il le sera la nuit prochaine.
          </p>
          {erreur && (
            <p role="alert" className="m-0 text-secondaire font-bold text-alerte">
              {erreur}
            </p>
          )}
          <div className="flex flex-wrap justify-end gap-2">
            <Button onClick={fermer}>Annuler</Button>
            <Button type="submit" variant="primary" aria-disabled={ecrire.isPending || undefined}>
              Enregistrer
            </Button>
          </div>
        </form>
      ) : (
        <>
          <Paragraphes resume={resume} />
          {resume.by_hand && resume.edited_by && <p className="m-0 text-xs text-texte-discret">Corrigé par {resume.edited_by}</p>}
        </>
      )}
    </section>
  );
}
