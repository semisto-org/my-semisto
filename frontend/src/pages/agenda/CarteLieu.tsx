import { useEffect, useRef, useState } from "react";
import type { MeetingPage } from "../../api/meetings";
import "../../../../app/assets/stylesheets/leaflet.css";

// #381 : la petite carte du lieu d'un événement, dans le panneau de l'Agenda. Le point vient SEULEMENT du lieu de
// formation du projet (`training_location`, ses latitude et longitude saisies à la main) : aucun géocodage, aucun
// service de plus. Les tuiles sont celles de la carte de l'annuaire (OpenStreetMap), Leaflet celui que la v1
// vendorise, chargé à l'ouverture et détruit au démontage. Le nom et l'adresse restent écrits à côté : la carte
// n'est jamais la seule façon de savoir où aller.

type Leaflet = typeof import("../../../../vendor/javascript/leaflet.js");
type Lieu = NonNullable<MeetingPage["training_location"]>;

const TUILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
const ATTRIBUTION = "&copy; <a href='https://www.openstreetmap.org/copyright'>OpenStreetMap</a>";
const ZOOM = 15;

// Le même fournisseur que les tuiles : la carte complète, centrée sur le point, épingle posée.
export function lienCarte(l: Lieu): string {
  const lat = l.latitude.toFixed(6);
  const lon = l.longitude.toFixed(6);
  return `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lon}#map=${ZOOM}/${lat}/${lon}`;
}

export function CarteLieu({ lieu }: { lieu: Lieu }) {
  const toile = useRef<HTMLDivElement>(null);
  const [L, setL] = useState<Leaflet | null>(null);

  useEffect(() => {
    let vivant = true;
    void import("../../../../vendor/javascript/leaflet.js").then((mod) => vivant && setL(mod));
    return () => {
      vivant = false;
    };
  }, []);

  useEffect(() => {
    if (!L || !toile.current) return;
    const point: [number, number] = [lieu.latitude, lieu.longitude];
    const m = L.map(toile.current, { zoomControl: false, scrollWheelZoom: false }).setView(point, ZOOM);
    L.control.zoom({ position: "bottomright", zoomInTitle: "Zoomer", zoomOutTitle: "Dézoomer" }).addTo(m);
    L.tileLayer(TUILES, { attribution: ATTRIBUTION, maxZoom: 19 }).addTo(m);
    const icone = L.divIcon({
      className: "",
      html: '<span class="block size-5 rounded-pilule border-2 border-surface bg-prune shadow-infobulle" aria-hidden="true"></span>',
      iconSize: [20, 20],
      iconAnchor: [10, 10],
    });
    L.marker(point, { icon: icone, keyboard: false }).addTo(m);
    // Le tiroir s'ouvre en glissant : la carte se remesure quand sa boîte change, sinon des tuiles manquent.
    const mesure = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(() => m.invalidateSize());
    mesure?.observe(toile.current);
    return () => {
      mesure?.disconnect();
      m.remove();
    };
  }, [L, lieu.latitude, lieu.longitude]);

  return (
    <section aria-labelledby="panneau-lieu-formation" className="flex flex-col gap-2" data-testid="panneau-carte">
      <div className="flex flex-col gap-0.5">
        <h3 id="panneau-lieu-formation" className="text-sur-titre font-black uppercase tracking-sur-titre text-texte-discret">
          Lieu de formation
        </h3>
        <p className="m-0 text-courant font-bold text-encre" data-testid="panneau-carte-nom">
          {lieu.name}
        </p>
        {lieu.address && (
          <p className="m-0 text-courant text-encre-douce" data-testid="panneau-carte-adresse">
            {lieu.address}
          </p>
        )}
      </div>
      <div className="isolate overflow-hidden rounded-champ border border-encre/10 bg-fond-vide">
        <div ref={toile} role="region" aria-label={`Carte : ${lieu.name}`} className="h-48 w-full" data-testid="panneau-carte-toile" />
      </div>
      <a
        href={lienCarte(lieu)}
        target="_blank"
        rel="noreferrer noopener"
        className="inline-flex items-center self-start font-bold text-prune underline underline-offset-2 max-md:min-h-11"
        data-testid="panneau-carte-lien"
      >
        Ouvrir la carte{" "}<span className="sr-only">de {lieu.name} sur OpenStreetMap (nouvel onglet)</span>
      </a>
    </section>
  );
}
