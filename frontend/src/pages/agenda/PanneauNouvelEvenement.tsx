import { useId } from "react";
import { useNavigate } from "react-router";
import { useEventComposerNew } from "../../api/events";
import { classesBouton } from "../../ui/Button";
import { Skeleton } from "../../ui/Retours";
import { Tiroir } from "../../ui/Tiroir";
import { NouveauEvenementContenu, retourBorne } from "../events/Events";

// Opens from the Agenda « + » : the same composer as /events/new, without leaving the calendar (#381).

export type OuvertureComposer = {
  date: string | null;
  hubId: number | null;
  targetProjectId: string | null;
  nextFrom: string | null;
  retour: string | null;
  origine: HTMLElement | null;
};

export function PanneauNouvelEvenement({
  ouverture,
  onFermer,
  onCree,
  onHubChange,
}: {
  ouverture: OuvertureComposer;
  onFermer: () => void;
  onCree: (jour: string) => void;
  onHubChange: (hubId: number | null) => void;
}) {
  const titreId = useId();
  const navigate = useNavigate();
  const composer = useEventComposerNew(ouverture.hubId, ouverture.date, ouverture.targetProjectId, ouverture.nextFrom);
  const annuler = () => {
    const retour = retourBorne(ouverture.retour);
    if (retour && !retour.startsWith("/calendar")) void navigate(retour);
    else onFermer();
  };

  return (
    <Tiroir titreId={titreId} onFermer={onFermer} retour={() => (ouverture.origine?.isConnected ? ouverture.origine : null)}>
      <article className="flex min-h-full flex-col gap-5 p-6" data-testid="panneau-nouvel-evenement">
        <header className="flex items-start gap-3">
          <h2 id={titreId} tabIndex={-1} className="m-0 flex-1 text-h2 font-black text-encre outline-none">
            Ajouter l'événement
          </h2>
          <button type="button" onClick={onFermer} className={`${classesBouton("secondary")} max-md:h-11`} data-testid="composer-fermer">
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
          <NouveauEvenementContenu
            key={composer.data.hub.id}
            c={composer.data}
            onHubChange={(id) => onHubChange(Number(id))}
            retour={retourBorne(ouverture.retour) ?? "/agenda"}
            onSuccess={onCree}
            onCancel={annuler}
          />
        )}
      </article>
    </Tiroir>
  );
}