import { useEffect, useState } from "react";
import "../../../styles/carte.css";

// Leaflet as the other maps load it: on first use only.
export type Leaflet = typeof import("../../../../../vendor/javascript/leaflet.js");
export type LeafletMap = import("../../../../../vendor/javascript/leaflet.js").Map;
export type LeafletGroup = import("../../../../../vendor/javascript/leaflet.js").LayerGroup;
export type LeafletMarker = import("../../../../../vendor/javascript/leaflet.js").Marker;

export function useLeaflet() {
  const [L, setL] = useState<Leaflet | null>(null);
  useEffect(() => {
    let alive = true;
    void import("../../../../../vendor/javascript/leaflet.js").then((mod) => alive && setL(mod));
    return () => {
      alive = false;
    };
  }, []);
  return L;
}

// One finger scrolls the page on a phone; a pinch and the buttons still zoom.
export function openMap(L: Leaflet, canvas: HTMLElement, zoomAt: string): { map: LeafletMap; close: () => void } {
  const map = L.map(canvas, { zoomControl: false, scrollWheelZoom: false, dragging: !L.Browser.mobile, touchZoom: true });
  map.attributionControl.setPrefix(false);
  L.control.zoom({ position: zoomAt, zoomInTitle: "Zoomer", zoomOutTitle: "Dézoomer" }).addTo(map);
  L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
    attribution: "&copy; <a href='https://www.openstreetmap.org/copyright' target='_blank' rel='noreferrer noopener'>OpenStreetMap</a>",
    maxZoom: 18,
  }).addTo(map);
  const size = typeof ResizeObserver === "undefined" ? null : new ResizeObserver(() => map.invalidateSize());
  size?.observe(canvas);
  return {
    map,
    close: () => {
      size?.disconnect();
      map.remove();
    },
  };
}

export const PIN = `<svg aria-hidden="true" width="34" height="34" viewBox="0 0 24 24" class="text-prune drop-shadow" fill="currentColor"><path d="M12 22s-7-6.5-7-12a7 7 0 0 1 14 0c0 5.5-7 12-7 12z"/><circle cx="12" cy="10" r="2.6" fill="white"/></svg>`;
