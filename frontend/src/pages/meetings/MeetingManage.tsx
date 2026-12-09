import { useState } from "react";
import { useNavigate } from "react-router";
import { useDeleteMeeting, useMeetingMode, type MeetingPage } from "../../api/meetings";
import { ConfirmationEnLigne } from "../../ui/ConfirmationEnLigne";
import { bouton } from "../academy/CadreAcademy";
import { refusal, useRefocus, type Feedback } from "./Common";
import { aDesGestesDeRangement, MeetingRangement, PersonnesPrevenues } from "./MeetingRangement";

// The management gestures of the v1 event menu that were still on the v1
// screen (the move, the archive, the spotlight and the comments are in
// `MeetingRangement`): « Quitter le mode réunion » (or take it back, « Passer en mode
// réunion »), for the organizers, never while the meeting runs, and
// « Supprimer », with the rights of Modifier, which asks first and, on a
// series, offers « Cet événement », « Celui-ci et les suivants » and
// « Toute la série ». Leaving the meeting mode only hides the agenda, the
// transcript and the minutes: nothing is deleted, and the confirmation says so.

type Scope = "this" | "following" | "all";

const neutre = `${bouton} border border-loam-900/15 bg-white text-loam-800`;
const danger = `${bouton} border border-danger-700 bg-white text-danger-700`;

export function MeetingManage({ m, feedback }: { m: MeetingPage; feedback: Feedback }) {
  const e = m.event;
  const mode = useMeetingMode(m.id);
  const supprimer = useDeleteMeeting(m.id);
  const navigate = useNavigate();
  const refocus = useRefocus();
  const [ouvert, setOuvert] = useState<"mode" | Scope | null>(null);
  const reunion = m.meeting_mode;
  const peutMode = Boolean(e.can_toggle_meeting_mode);
  const peutSupprimer = Boolean(e.can_delete);
  const rangement = aDesGestesDeRangement(e);
  if (!peutMode && !peutSupprimer && !rangement) return <PersonnesPrevenues e={e} />;

  const basculer = () => {
    if (mode.isPending) return;
    feedback.clear();
    const voulu = !reunion;
    mode.mutate(voulu, {
      onSuccess: () => {
        setOuvert(null);
        feedback.announce(voulu ? "Le mode réunion est activé : l'ordre du jour et le compte rendu reviennent." : "Le mode réunion est désactivé. Rien n'est supprimé : le réactiver retrouve l'ordre du jour et le compte rendu.");
        refocus("meeting-mode");
      },
      onError: (err) => {
        setOuvert(null);
        feedback.fail(err);
        refocus("meeting-mode");
      },
    });
  };

  const confirmerSuppression = (scope: Scope) => {
    if (supprimer.isPending) return;
    feedback.clear();
    supprimer.mutate({ scope, hubId: m.next_edition?.hub_id }, {
      onSuccess: () => void navigate("/agenda", { state: { message: scope === "all" ? "Série supprimée." : "Événement supprimé." } }),
      onError: (err) => {
        setOuvert(null);
        feedback.refuse(refusal(err));
        refocus(`meeting-delete-${scope}`);
      },
    });
  };

  const entrees: [Scope, string][] = e.in_series
    ? [
        ["this", "Supprimer cet événement"],
        ["following", "Supprimer celui-ci et les suivants"],
        ["all", "Supprimer toute la série"],
      ]
    : [["this", reunion ? "Supprimer la réunion" : "Supprimer l'événement"]];

  return (
    <>
    <section aria-labelledby="meeting-manage-title" className="flex flex-col gap-3 border-t border-loam-900/10 pt-5" data-testid="meeting-manage">
      <h2 id="meeting-manage-title" className="m-0 text-xl font-extrabold text-loam-800">
        {reunion ? "Gérer la réunion" : "Gérer l'événement"}
      </h2>
      <ul className="m-0 flex list-none flex-wrap items-center gap-2 p-0">
        {peutMode && (
          <li>
            <button
              type="button"
              data-focus="meeting-mode"
              aria-expanded={ouvert === "mode"}
              aria-disabled={mode.isPending || undefined}
              onClick={() => {
                // Only leaving the mode asks, and only when there is something to hide.
                if (reunion && e.meeting_data) setOuvert(ouvert === "mode" ? null : "mode");
                else basculer();
              }}
              className={`${neutre} aria-disabled:cursor-wait aria-disabled:opacity-60`}
              data-testid="meeting-mode-toggle"
            >
              {reunion ? "Quitter le mode réunion" : "Passer en mode réunion"}
            </button>
          </li>
        )}
        {peutSupprimer &&
          entrees.map(([scope, libelle]) => (
            <li key={scope}>
              <button
                type="button"
                data-focus={`meeting-delete-${scope}`}
                aria-expanded={ouvert === scope}
                onClick={() => setOuvert(ouvert === scope ? null : scope)}
                className={danger}
                data-testid={`meeting-delete-${scope}`}
              >
                {libelle}
              </button>
            </li>
          ))}
      </ul>
      {rangement && <MeetingRangement m={m} feedback={feedback} />}
      {ouvert === "mode" && reunion && (
        <ConfirmationEnLigne
          texte="Quitter le mode réunion ? L'ordre du jour, le transcript et le compte rendu seront masqués. Rien n'est supprimé : réactiver le mode réunion les retrouve."
          libelle="Oui, quitter le mode réunion"
          libelleRetour="Non, rester en mode réunion"
          nommeeParLaQuestion
          envoi={mode.isPending}
          onConfirmer={basculer}
          onAnnuler={() => {
            setOuvert(null);
            refocus("meeting-mode");
          }}
          testId="meeting-mode-confirm"
        />
      )}
      {ouvert && ouvert !== "mode" && peutSupprimer && (
        <ConfirmationEnLigne
          texte={ouvert === "all" ? "Supprimer toute la série ?" : reunion ? "Supprimer cette réunion ?" : "Supprimer cet événement ?"}
          libelle="Oui, supprimer"
          libelleRetour="Annuler"
          nommeeParLaQuestion
          danger
          envoi={supprimer.isPending}
          onConfirmer={() => confirmerSuppression(ouvert)}
          onAnnuler={() => {
            setOuvert(null);
            refocus(`meeting-delete-${ouvert}`);
          }}
          testId="meeting-delete-confirm"
        />
      )}
    </section>
    <PersonnesPrevenues e={e} />
    </>
  );
}
