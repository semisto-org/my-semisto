import { useEffect, useRef, useState } from "react";
import type { MeetingPage } from "../../api/meetings";
import { FOCUS } from "../../ui/Button";
import "../../styles/card.css";
import { LABEL as LABEL_CLASS } from "./EventPanel";
import { directionsLink } from "./directionsLink";

// #381 : la petite carte du lieu d'un événement, dans le panneau de l'Agenda. Le point vient SEULEMENT du lieu de
// formation du projet (`training_location`, ses latitude et longitude saisies à la main) : aucun géocodage. Les tuiles
// sont celles de la carte de l'annuaire (OpenStreetMap), Leaflet celui que la v1 vendorise, chargé à l'ouverture et
// détruit au démontage ; ses contrôles partagent `carte-leaflet` (card.css) avec l'annuaire. Le nom et l'adresse
// restent écrits à côté : la carte n'est jamais la seule façon de savoir où aller.

type Leaflet = typeof import("../../../../vendor/javascript/leaflet.js");
type Venue = NonNullable<MeetingPage["training_location"]>;

const TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
const ATTRIBUTION = "&copy; <a href='https://www.openstreetmap.org/copyright' target='_blank' rel='noreferrer noopener'>OpenStreetMap</a>";
const ZOOM = 15;

// « Itinéraire » : le lien des pages publiques v1 (event_registrations_helper), mais vers les coordonnées enregistrées
// plutôt que le texte du lieu. Un simple lien : rien n'est envoyé à Google tant qu'on ne clique pas.
export { directionsLink } from "./directionsLink";

export function VenueCard({ location: venue }: { location: Venue }) {
  const canvas = useRef<HTMLDivElement>(null);
  const [L, setL] = useState<Leaflet | null>(null);

  useEffect(() => {
    let live = true;
    void import("../../../../vendor/javascript/leaflet.js").then((mod) => live && setL(mod));
    return () => {
      live = false;
    };
  }, []);

  useEffect(() => {
    if (!L || !canvas.current) return;
    const point: [number, number] = [venue.latitude, venue.longitude];
    // Sur un téléphone, le tiroir plein écran défile sous le doigt : un seul doigt ne déplace pas la carte (le pincement
    // et les boutons zooment toujours).
    const m = L.map(canvas.current, { zoomControl: false, scrollWheelZoom: false, dragging: !L.Browser.mobile, touchZoom: true }).setView(point, ZOOM);
    m.attributionControl.setPrefix(false);
    L.control.zoom({ position: "bottomright", zoomInTitle: "Zoomer", zoomOutTitle: "Dézoomer" }).addTo(m);
    L.tileLayer(TILES, { attribution: ATTRIBUTION, maxZoom: 19 }).addTo(m);
    const icon = L.divIcon({
      className: "",
      html: '<span class="block size-5 rounded-pilule border-2 border-surface bg-prune shadow-infobulle" aria-hidden="true"></span>',
      iconSize: [20, 20],
      iconAnchor: [10, 10],
    });
    L.marker(point, { icon: icon, keyboard: false }).addTo(m);
    // Le tiroir s'ouvre en glissant : la carte se remesure quand sa boîte change, sinon des tuiles manquent.
    const measure = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(() => m.invalidateSize());
    measure?.observe(canvas.current);
    return () => {
      measure?.disconnect();
      m.remove();
    };
  }, [L, venue.latitude, venue.longitude]);

  return (
    <section aria-labelledby="panneau-lieu-formation" className="flex flex-col gap-2" data-testid="panneau-carte">
      <div className="flex flex-col gap-0.5">
        <h3 id="panneau-lieu-formation" className={LABEL_CLASS}>
          Lieu de formation
        </h3>
        <p className="m-0 text-courant font-bold text-encre" data-testid="panneau-carte-nom">
          {venue.name}
        </p>
        {venue.address && (
          <p className="m-0 text-courant text-encre-douce" data-testid="panneau-carte-adresse">
            {venue.address}
          </p>
        )}
      </div>
      <div role="group" aria-label={`Carte : ${venue.name}`} className="isolate overflow-hidden rounded-champ border border-encre/10 bg-fond-vide">
        <div ref={canvas} className="carte-leaflet h-48 w-full" data-testid="panneau-carte-toile" />
      </div>
      <a
        href={directionsLink(venue)}
        target="_blank"
        rel="noreferrer noopener"
        className={`inline-flex items-center self-start font-bold text-prune underline underline-offset-2 hover:text-encre max-md:min-h-11 ${FOCUS}`}
        data-testid="panneau-carte-itineraire"
      >
        Itinéraire{" "}
        <span className="sr-only">
          vers {venue.name} sur Google Maps (nouvel onglet)
        </span>
      </a>
    </section>
  );
}
