import { useEffect, useRef } from "react";
import type { Point } from "../../../api/academyVenues";
import { openMap, PIN, useLeaflet, type LeafletMap, type LeafletMarker } from "./leaflet";

// One venue on a small map; with `onMove`, its point can be dragged.
export function PointMap({ point, label, onMove, className }: { point: Point; label: string; onMove?: (point: Point) => void; className: string }) {
  const canvas = useRef<HTMLDivElement>(null);
  const map = useRef<LeafletMap | null>(null);
  const marker = useRef<LeafletMarker | null>(null);
  const L = useLeaflet();
  const move = useRef(onMove);
  move.current = onMove;
  const movable = Boolean(onMove);

  useEffect(() => {
    if (!L || !canvas.current) return;
    const { map: m, close } = openMap(L, canvas.current, "topright");
    m.setView(point, 13);
    map.current = m;
    const pin = L.marker(point, {
      icon: L.divIcon({ className: "", html: PIN, iconSize: [34, 34], iconAnchor: [17, 31] }),
      keyboard: false,
      draggable: movable,
      autoPan: true,
    }).addTo(m);
    pin.on("dragend", () => {
      const at = pin.getLatLng();
      move.current?.([Number(at.lat.toFixed(6)), Number(at.lng.toFixed(6))]);
    });
    marker.current = pin;
    return () => {
      close();
      map.current = null;
      marker.current = null;
    };
    // The next effect follows the point.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [L, movable]);

  const [lat, lng] = point;
  useEffect(() => {
    const at = marker.current?.getLatLng();
    if (!at || (at.lat === lat && at.lng === lng)) return;
    marker.current?.setLatLng([lat, lng]);
    map.current?.panTo([lat, lng]);
  }, [lat, lng]);

  return (
    <div role="group" aria-label={`Carte : ${label}`} className={`relative isolate overflow-hidden bg-fond-vide ${className}`}>
      <div ref={canvas} className="carte-leaflet absolute inset-0" data-testid="venue-point" />
    </div>
  );
}
