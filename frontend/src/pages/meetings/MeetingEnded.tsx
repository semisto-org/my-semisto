import { useState } from "react";
import { useResetMeeting, useResumeMeeting, type MeetingPage } from "../../api/meetings";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton } from "../academy/CadreAcademy";
import { useRefocus, type Feedback } from "./Common";

// « Réunion terminée » (Michael, 2026-12-21) : l'état se lit en tête de page,
// pour tout le monde. Une réunion terminée par erreur se rattrape d'ici, sans
// passer par « ··· » : « Reprendre la réunion » (elle revient en cours) ou
// « Elle n'a pas eu lieu » (elle redevient à venir). Ces deux gestes sont aux
// organisateurs et aux admins du hub (`can_resume_meeting`, `can_reset_meeting`).

const reprendre = `${bouton} border-2 border-prune bg-white text-prune aria-disabled:cursor-wait aria-disabled:opacity-70`;
const neutre = `${bouton} border border-encre/14 bg-white text-encre-douce hover:text-encre`;

export function MeetingEnded({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const resume = useResumeMeeting(m.id);
  const reset = useResetMeeting(m.id);
  const refocus = useRefocus();
  const [confirmer, setConfirmer] = useState(false);
  const peutReprendre = Boolean(m.can_resume_meeting);
  const peutRemettre = Boolean(m.can_reset_meeting);
  const gestes = peutReprendre || peutRemettre;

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
          {gestes && (
            <p className="m-0 text-sm text-encre-douce">
              Terminée par erreur ? Reprends-la ou signale qu'elle n'a pas eu lieu. Le compte rendu, les notes et les tâches restent.
            </p>
          )}
        </div>
        {gestes && !confirmer && (
          <div className="flex flex-wrap gap-2">
            {peutReprendre && (
              <button
                type="button"
                data-focus="meeting-ended-resume"
                aria-disabled={resume.isPending || undefined}
                className={reprendre}
                data-testid="meeting-ended-resume"
                onClick={() => {
                  if (resume.isPending) return;
                  feedback.clear();
                  resume.mutate(undefined, {
                    onSuccess: () => {
                      feedback.announce("La réunion est de nouveau en cours.");
                      refocus("meeting-title");
                    },
                    onError: feedback.fail,
                  });
                }}
              >
                {resume.isPending ? "Reprise…" : "Reprendre la réunion"}
              </button>
            )}
            {peutRemettre && (
              <button
                type="button"
                data-focus="meeting-ended-reset"
                className={neutre}
                data-testid="meeting-ended-reset"
                onClick={() => setConfirmer(true)}
              >
                Elle n'a pas eu lieu
              </button>
            )}
          </div>
        )}
      </div>
      {confirmer && peutRemettre && (
        <ConfirmationEnLigne
          texte="Remettre la réunion à venir ? Le compte rendu, les notes et les tâches restent."
          libelle="Remettre à venir"
          nommeeParLaQuestion
          envoi={reset.isPending}
          testId="meeting-ended-reset-confirm"
          libelleRetour="Ne rien changer"
          onConfirmer={() => {
            feedback.clear();
            reset.mutate(undefined, {
              onSuccess: () => {
                setConfirmer(false);
                feedback.announce("La réunion est de nouveau à venir.");
                refocus("meeting-title");
              },
              onError: feedback.fail,
            });
          }}
          onAnnuler={() => {
            setConfirmer(false);
            refocus("meeting-ended-reset");
          }}
        />
      )}
    </section>
  );
}
