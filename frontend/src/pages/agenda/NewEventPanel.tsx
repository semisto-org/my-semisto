import { useId } from "react";
import { useNavigate } from "react-router";
import { useEventComposerNew } from "../../api/events";
import { classesButton } from "../../ui/Button";
import { Skeleton } from "../../ui/Feedback";
import { SideDrawer } from "../../ui/Drawer";
import { NewContentEvent, boundBack } from "../events/Events";

// Opens from the Agenda « + » : the same composer as /events/new, without leaving the calendar (#381).

export type ComposerOpening = {
  date: string | null;
  hubId: number | null;
  targetProjectId: string | null;
  nextFrom: string | null;
  return_to: string | null;
  origin: HTMLElement | null;
};

export function NewEventPanel({
  opening,
  onClose,
  onCreated,
  onHubChange,
}: {
  opening: ComposerOpening;
  onClose: () => void;
  onCreated: (day: string) => void;
  onHubChange: (hubId: number | null) => void;
}) {
  const titleId = useId();
  const navigate = useNavigate();
  const composer = useEventComposerNew(opening.hubId, opening.date, opening.targetProjectId, opening.nextFrom);
  const cancel = () => {
    const back = boundBack(opening.return_to);
    if (back && !back.startsWith("/calendar")) void navigate(back);
    else onClose();
  };

  return (
    <SideDrawer titleId={titleId} onClose={onClose} return_to={() => (opening.origin?.isConnected ? opening.origin : null)}>
      <article className="flex min-h-full flex-col gap-5 p-6" data-testid="panneau-nouvel-evenement">
        <header className="flex items-start gap-3">
          <h2 id={titleId} tabIndex={-1} className="m-0 flex-1 text-h2 font-black text-encre outline-none">
            Ajouter l'événement
          </h2>
          <button type="button" onClick={onClose} className={`${classesButton("secondary")} max-md:h-11`} data-testid="composer-fermer">
            Fermer
          </button>
        </header>

        {composer.isPending && <Skeleton label="Chargement du composer…" />}
        {composer.isError && (
          <p role="alert" className="m-0 text-encre">
            Le composer ne s'ouvre pas. Réessaie dans un instant.
          </p>
        )}
        {composer.data && (
          <NewContentEvent
            key={composer.data.hub.id}
            c={composer.data}
            onHubChange={(id) => onHubChange(Number(id))}
            return_to={boundBack(opening.return_to) ?? "/agenda"}
            onSuccess={onCreated}
            onCancel={cancel}
          />
        )}
      </article>
    </SideDrawer>
  );
}