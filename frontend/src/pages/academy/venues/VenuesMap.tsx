import { useEffect, useRef, type ReactNode } from "react";
import type { Point } from "../../../api/academyVenues";
import { VERDICTS, type Judged, type Verdict } from "./fit";
import { openMap, useLeaflet, type LeafletGroup, type LeafletMap } from "./leaflet";

// The venues on the map, each pin saying whether it suits: ✓ fits, ? to check,
// × does not. The list beside it says the same in words.

const LOOK: Record<Verdict, { size: number; tint: string }> = {
  fits: { size: 32, tint: "bg-vert-action text-white border-white" },
  check: { size: 26, tint: "bg-white text-encre border-ton-attention" },
  unfit: { size: 20, tint: "bg-fond-vide text-texte-discret border-texte-discret" },
};
const SELECTED = 40;

// Belgium and its edges: a venue further away has its own button instead of shrinking the map.
const near = ([lat, lng]: Point) => lat > 49.3 && lat < 51.7 && lng > 2.3 && lng < 6.6;
export const isFar = (v: Judged) => v.point !== null && !near(v.point);

export function VenuesMap({
  venues,
  selected,
  onSelect,
  cardHeight,
  className,
  children,
}: {
  venues: Judged[];
  selected: number | null;
  onSelect: (id: number) => void;
  // What the card laid over the bottom of the map hides, in pixels.
  cardHeight: number;
  className: string;
  children?: ReactNode;
}) {
  const canvas = useRef<HTMLDivElement>(null);
  const map = useRef<LeafletMap | null>(null);
  const pins = useRef<LeafletGroup | null>(null);
  const L = useLeaflet();
  const select = useRef(onSelect);
  select.current = onSelect;
  const margins = { paddingTopLeft: [40, 72] as [number, number], paddingBottomRight: [64, cardHeight + 28] as [number, number] };

  useEffect(() => {
    if (!L || !canvas.current) return;
    const { map: m, close } = openMap(L, canvas.current, "topright");
    m.setView([50.45, 4.7], 8);
    map.current = m;
    pins.current = L.layerGroup().addTo(m);
    return () => {
      close();
      map.current = null;
    };
  }, [L]);

  // The frame follows the venues, never the choice of one.
  const placed = venues.filter((v) => v.point && near(v.point));
  const frame = placed.map((v) => v.id).sort((a, b) => a - b).join(",");
  useEffect(() => {
    if (!L || !map.current || !placed.length) return;
    map.current.fitBounds(L.latLngBounds(placed.map((v) => v.point!)), { ...margins, maxZoom: 11 });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [L, frame]);

  useEffect(() => {
    const group = pins.current;
    if (!L || !group) return;
    const focused = canvas.current?.contains(document.activeElement) ? document.activeElement?.getAttribute("data-venue") : null;
    group.clearLayers();
    // Venues of one town share its point: they fan out so each can be clicked.
    const seen = new Map<string, number>();
    for (const v of venues) {
      if (!v.point) continue;
      const key = v.point.map((n) => n.toFixed(3)).join();
      const n = seen.get(key) ?? 0;
      seen.set(key, n + 1);
      const on = v.id === selected;
      const { size: normal, tint } = LOOK[v.verdict];
      const size = on ? SELECTED : normal;
      const marker = L.marker([v.point[0] + n * 0.012, v.point[1] + n * 0.02], {
        icon: L.divIcon({
          className: "",
          html: `<span aria-hidden="true" class="flex size-full items-center justify-center rounded-full border-[2.5px] text-sm font-black leading-none shadow-infobulle ${tint} ${on ? "!border-encre" : ""}">${VERDICTS[v.verdict].sign}</span>`,
          iconSize: [size, size],
          iconAnchor: [size / 2, size / 2],
        }),
        keyboard: true,
        title: v.name,
        zIndexOffset: on ? 2000 : v.verdict === "fits" ? 1000 : v.verdict === "check" ? 500 : 0,
      })
        .on("click", () => select.current(v.id))
        .addTo(group);
      const el = marker.getElement();
      el?.setAttribute("aria-label", `${v.name}${v.town ? `, ${v.town}` : ""} : ${VERDICTS[v.verdict].label}`);
      el?.setAttribute("aria-pressed", String(on));
      el?.setAttribute("data-venue", String(v.id));
      el?.classList.add("rounded-full", "focus-visible:outline-3", "focus-visible:outline-offset-2", "focus-visible:outline-prune");
      if (focused === String(v.id)) el?.focus();
    }
  }, [L, venues, selected]);

  const chosen = venues.find((v) => v.id === selected)?.point;
  const first = useRef(true);
  useEffect(() => {
    if (!L || !map.current || !chosen) return;
    if (first.current) {
      first.current = false;
      if (near(chosen)) return;
    }
    map.current.panInside(chosen, margins);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [L, selected]);

  return (
    <div role="region" aria-label="Carte des lieux" className={`relative isolate overflow-hidden rounded-[22px] bg-fond-vide shadow-carte-douce ${className}`}>
      <div ref={canvas} className="carte-leaflet absolute inset-0" data-testid="venues-map" />
      {children}
    </div>
  );
}
