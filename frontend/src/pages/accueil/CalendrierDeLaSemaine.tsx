import { useMemo, useState, type ReactNode } from "react";
import { SANS_FILTRE, useAgenda, type Evenement } from "../../api/agenda";
import { useAnnouncer } from "../../lib/announce";
import { ajouterJours, joursEntre, lundiDe, plage } from "../../lib/dates";
import { classesBouton, FOCUS } from "../../ui/Button";
import { Card } from "../../ui/Card";
import { TextLink } from "../../ui/Navigation";
import { GrilleSemaine } from "../agenda/GrilleSemaine";
import { FournisseurPanneau, PanneauEvenement } from "../agenda/PanneauEvenement";

// « Cette semaine chez Semisto » on the home page (mockup « 4 · Coordination »), from md up: the week as the
// Agenda's hourly grid (Monday to Sunday, every hub together, each event at its place and for its length, the
// line of the current time). A click opens the Agenda's event panel without leaving the home page. One week
// back or forward stays on the home page; « Seulement tes événements » asks the server for the scope of
// « Ce qui me concerne ». On a phone the home page keeps its list (Accueil.tsx).

const rond = `inline-flex size-[30px] items-center justify-center rounded-full bg-surface text-encre ring-1 ring-inset ring-encre/14 hover:bg-canevas ${FOCUS}`;

export function CalendrierDeLaSemaine({ aujourdhui, surtitre }: { aujourdhui: string; surtitre: ReactNode }) {
  const [lundi, setLundi] = useState(() => lundiDe(aujourdhui));
  const [seulementMoi, setSeulementMoi] = useState(false);
  const dimanche = ajouterJours(lundi, 6);
  const jours = joursEntre(lundi, dimanche);
  const agenda = useAgenda(lundi, dimanche, { ...SANS_FILTRE, scope: seulementMoi ? "moi" : "tout" });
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
          <h2 id="t-semaine" className="m-0 mr-3 text-h2 font-black leading-tight text-encre">
            Agenda
          </h2>
          <span role="group" aria-label="Semaine" className="inline-flex items-center gap-1.5">
            <button type="button" className={rond} aria-label="Semaine précédente" onClick={() => setLundi(ajouterJours(lundi, -7))}>
              <span aria-hidden="true">‹</span>
            </button>
            <button type="button" className={classesBouton("secondary")} onClick={() => setLundi(lundiDe(aujourdhui))}>
              Aujourd'hui
            </button>
            <button type="button" className={rond} aria-label="Semaine suivante" onClick={() => setLundi(ajouterJours(lundi, 7))}>
              <span aria-hidden="true">›</span>
            </button>
          </span>
          <span className="ml-1 text-courant font-black text-encre" aria-live="polite">
            {plage(lundi, dimanche)}
          </span>
          <label className="ml-auto inline-flex min-h-11 cursor-pointer items-center gap-2 text-courant font-bold text-encre-douce md:min-h-8">
            <input type="checkbox" checked={seulementMoi} onChange={(ev) => setSeulementMoi(ev.target.checked)} className="size-4 accent-prune" />
            Seulement tes événements
          </label>
          <TextLink to={`/agenda?date=${lundi}${seulementMoi ? "&scope=moi" : ""}`} className="inline-flex min-h-11 items-center text-corps md:min-h-8">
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
