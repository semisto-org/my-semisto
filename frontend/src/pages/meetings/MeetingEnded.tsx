import { useState } from "react";
import { useResetMeeting, useMeetingSummary, type MeetingPage } from "../../api/meetings";
import { ConfirmationOnline } from "../../ui/InlineConfirmation";
import { button as buttonClass } from "../academy/AcademyLayout";
import { useRefocus, type Feedback } from "./Common";

// « Réunion terminée » (Michael, 2026-12-21) : l'état se lit en tête de page,
// pour tout le monde. Une réunion terminée par erreur se rattrape d'ici, sans
// passer par « ··· » : « Reprendre la réunion » (elle revient en cours) ou
// « Elle n'a pas eu lieu » (elle redevient à venir). Ces deux gestes sont aux
// organisateurs et aux admins du hub (`can_resume_meeting`, `can_reset_meeting`).

const resumeClass = `${buttonClass} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutralClass = `${buttonClass} border border-encre/14 bg-white text-encre-douce hover:text-encre`;

export function MeetingEnded({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const summary = useMeetingSummary(m.id);
  const reset = useResetMeeting(m.id);
  const refocus = useRefocus();
  const [confirm, setConfirm] = useState(false);
  const canResume = Boolean(m.can_resume_meeting);
  const canRestore = Boolean(m.can_reset_meeting);
  const actions = canResume || canRestore;

  return (
    <section
      aria-labelledby="meeting-ended-title"
      className="flex flex-col gap-3 rounded-xl border border-encre/10 bg-tuile-ble px-4 py-3.5"
      data-testid="meeting-ended"
    >
      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-3">
        <div className="flex min-w-0 flex-col gap-0.5">
          <h2 id="meeting-ended-title" className="m-0 flex items-center gap-2 text-base font-extrabold text-encre">
            <span aria-hidden="true" className="inline-block size-2.5 shrink-0 rounded-full bg-ton-attention" />
            {m.ended_times ?? "Réunion terminée"}
          </h2>
          {actions && (
            <p className="m-0 text-sm text-encre-douce">
              Terminée par erreur ? Reprends-la ou signale qu'elle n'a pas eu lieu. Le compte rendu, les notes et les tâches restent.
            </p>
          )}
        </div>
        {actions && !confirm && (
          <div className="flex flex-wrap gap-2">
            {canResume && (
              <button
                type="button"
                data-focus="meeting-ended-resume"
                aria-disabled={summary.isPending || undefined}
                className={resumeClass}
                data-testid="meeting-ended-resume"
                onClick={() => {
                  if (summary.isPending) return;
                  feedback.clear();
                  summary.mutate(undefined, {
                    onSuccess: () => {
                      feedback.announce("La réunion est de nouveau en cours.");
                      refocus("meeting-title");
                    },
                    onError: feedback.fail,
                  });
                }}
              >
                {summary.isPending ? "Reprise…" : "Reprendre la réunion"}
              </button>
            )}
            {canRestore && (
              <button
                type="button"
                data-focus="meeting-ended-reset"
                className={neutralClass}
                data-testid="meeting-ended-reset"
                onClick={() => setConfirm(true)}
              >
                Elle n'a pas eu lieu
              </button>
            )}
          </div>
        )}
      </div>
      {confirm && canRestore && (
        <ConfirmationOnline
          texte="Remettre la réunion à venir ? Le compte rendu, les notes et les tâches restent."
          libelle="Remettre à venir"
          namedByQuestion
          envoi={reset.isPending}
          testId="meeting-ended-reset-confirm"
          backLabel="Ne rien changer"
          onConfirm={() => {
            feedback.clear();
            reset.mutate(undefined, {
              onSuccess: () => {
                setConfirm(false);
                feedback.announce("La réunion est de nouveau à venir.");
                refocus("meeting-title");
              },
              onError: feedback.fail,
            });
          }}
          onCancel={() => {
            setConfirm(false);
            refocus("meeting-ended-reset");
          }}
        />
      )}
    </section>
  );
}
