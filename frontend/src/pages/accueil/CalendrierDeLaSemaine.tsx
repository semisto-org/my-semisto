import { useMemo, useState, type ReactNode } from "react";
import { SANS_FILTRE, useAgenda, type Evenement } from "../../api/agenda";
import { useAnnouncer } from "../../lib/announce";
import { ajouterJours, joursEntre, lundiDe, plage } from "../../lib/dates";
import { classesBouton, FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { Icon } from "../../ui/Icon";
import { TextLink } from "../../ui/Navigation";
import { GrilleSemaine } from "../agenda/GrilleSemaine";
import { FournisseurPanneau, PanneauEvenement } from "../agenda/PanneauEvenement";

// « Cette semaine chez Semisto » on the home page (mockup « 4 · Coordination »), from md up: the week as the
// Agenda's hourly grid (Monday to Sunday, every hub together, each event at its place and for its length, the
// line of the current time). A click opens the Agenda's event panel without leaving the home page. One week
// back or forward stays on the home page. The request is the unchecked default: scope "tout", the whole
// collective. On a phone the home page keeps its list (Accueil.tsx).

// Same height as the secondary pill (`h-[38px]`), and 44 px on a phone so the row stays one touch target.
const rond = `inline-flex size-11 shrink-0 items-center justify-center rounded-full bg-surface text-encre ring-1 ring-inset ring-encre/14 hover:bg-canevas md:size-[38px] ${FOCUS}`;

export function CalendrierDeLaSemaine({ aujourdhui, surtitre }: { aujourdhui: string; surtitre: ReactNode }) {
  const [lundi, setLundi] = useState(() => lundiDe(aujourdhui));
  const dimanche = ajouterJours(lundi, 6);
  const jours = joursEntre(lundi, dimanche);
  const agenda = useAgenda(lundi, dimanche, SANS_FILTRE);
  const [ouvert, setOuvert] = useState<{ e: Evenement; origine: HTMLElement | null } | null>(null);
  const [annonce, annoncer] = useAnnouncer();

  const donnees = agenda.data;
  const plusieursHubs = (donnees?.hubs.length ?? 0) > 1;
  const nomDuHub = (id: number) => (plusieursHubs ? (donnees?.hubs.find((h) => h.id === id)?.name ?? null) : null);
  const evenements = useMemo(() => donnees?.evenements ?? [], [donnees]);

  return (
    <FournisseurPanneau value={(e, origine) => setOuvert({ e, origine })}>
      <Card aria-labelledby="t-semaine" data-testid="accueil-calendrier-semaine">
        {surtitre}
        <div className="mb-4 flex flex-wrap items-center gap-2">
          <span role="group" aria-label="Semaine" className="inline-flex items-center gap-1.5">
            <button type="button" className={rond} aria-label="Semaine précédente" onClick={() => setLundi(ajouterJours(lundi, -7))}>
              <Icon name="chevronGauche" size={20} />
            </button>
            <button type="button" className={`${classesBouton("secondary")} max-md:h-11`} onClick={() => setLundi(lundiDe(aujourdhui))}>
              Aujourd'hui
            </button>
            <button type="button" className={rond} aria-label="Semaine suivante" onClick={() => setLundi(ajouterJours(lundi, 7))}>
              <Icon name="chevronDroite" size={20} />
            </button>
          </span>
          <span className="ml-1 text-courant font-black text-encre" aria-live="polite">
            {plage(lundi, dimanche)}
          </span>
          <TextLink to={`/agenda?date=${lundi}`} className="ml-auto inline-flex min-h-11 items-center text-corps md:min-h-8">
            Ouvrir l'agenda
          </TextLink>
        </div>

        {agenda.isError && !donnees ? (
          <div role="alert" className="flex flex-wrap items-center gap-3 py-6">
            <p className="m-0">Impossible de charger ta semaine.</p>
            <button type="button" onClick={() => void agenda.refetch()} className={classesBouton("primary")}>
              Réessayer
            </button>
          </div>
        ) : !donnees ? (
          <p role="status" className="m-0 py-10 text-center text-texte-discret">
            Chargement de ta semaine…
          </p>
        ) : (
          <div aria-busy={agenda.isFetching}>
            <GrilleSemaine jours={jours} donnees={donnees} evenements={evenements} taches={[]} aujourdhui={aujourdhui} nomDuHub={nomDuHub} />
          </div>
        )}
        <p role="status" className="sr-only">
          {annonce}
        </p>
        {ouvert && (
          <PanneauEvenement
            key={ouvert.e.id}
            e={ouvert.e}
            origine={ouvert.origine}
            nomDuHub={nomDuHub}
            libelleDuPole={(cle) => donnees?.poles.find((p) => p.key === cle)?.label}
            onFermer={() => setOuvert(null)}
            onSupprime={(message) => {
              setOuvert(null);
              annoncer(message);
              void agenda.refetch();
            }}
          />
        )}
      </Card>
    </FournisseurPanneau>
  );
}
