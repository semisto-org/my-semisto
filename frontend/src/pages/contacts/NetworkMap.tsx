import { useEffect, useRef, useState } from "react";
import type { ListEntry } from "../../api/contactLists";
import { Icon } from "../../ui/Icon";
import "../../styles/carte.css";

// The map of a network list (CRM lot 3, mock-up of 2026-12-24): one pin per
// member at their COMMUNE (never their address, `CommunePosition`), the chosen
// one in ink with its name, and the request's commune as a flag. Leaflet is the
// one the directory map loads, on first use, removed on unmount. The list stays
// beside it: the map is never the only way to read who is where.

type Leaflet = typeof import("../../../../vendor/javascript/leaflet.js");

const TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png";
const ATTRIBUTION =
  "&copy; <a href='https://www.openstreetmap.org/copyright' target='_blank' rel='noreferrer noopener'>OpenStreetMap</a>";
const CENTER: [number, number] = [50.45, 4.6];

const esc = (v: unknown) =>
  String(v ?? "").replace(
    /[&<>"']/g,
    (c) =>
      ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
        c
      ] as string,
  );

const PIN = (color: string, size: number) =>
  `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="white" stroke="${color}" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 21s-6.5-5.6-6.5-11a6.5 6.5 0 0 1 13 0c0 5.4-6.5 11-6.5 11z"/><circle cx="12" cy="10" r="2.4"/></svg>`;

export function NetworkMap({
  rows,
  color,
  selected,
  onSelect,
  request,
  label,
}: {
  rows: ListEntry[];
  color: string;
  selected: number | null;
  onSelect: (id: number) => void;
  request: { title: string; point: [number, number] | null } | null;
  label: string;
}) {
  const canvas = useRef<HTMLDivElement>(null);
  const [L, setL] = useState<Leaflet | null>(null);
  const map = useRef<
    import("../../../../vendor/javascript/leaflet.js").Map | null
  >(null);
  const layer = useRef<
    import("../../../../vendor/javascript/leaflet.js").LayerGroup | null
  >(null);
  const select = useRef(onSelect);
  select.current = onSelect;

  useEffect(() => {
    let alive = true;
    void import("../../../../vendor/javascript/leaflet.js").then(
      (mod) => alive && setL(mod),
    );
    return () => {
      alive = false;
    };
  }, []);

  useEffect(() => {
    if (!L || !canvas.current) return;
    const m = L.map(canvas.current, {
      zoomControl: false,
      scrollWheelZoom: false,
      dragging: !L.Browser.mobile,
      touchZoom: true,
    }).setView(CENTER, 8);
    m.attributionControl.setPrefix(false);
    L.control
      .zoom({
        position: "topright",
        zoomInTitle: "Zoomer",
        zoomOutTitle: "Dézoomer",
      })
      .addTo(m);
    L.tileLayer(TILES, { attribution: ATTRIBUTION, maxZoom: 15 }).addTo(m);
    map.current = m;
    layer.current = L.layerGroup().addTo(m);
    const size =
      typeof ResizeObserver === "undefined"
        ? null
        : new ResizeObserver(() => m.invalidateSize());
    size?.observe(canvas.current);
    return () => {
      size?.disconnect();
      m.remove();
      map.current = null;
    };
  }, [L]);

  useEffect(() => {
    const m = map.current;
    const group = layer.current;
    if (!L || !m || !group) return;
    group.clearLayers();
    const points: [number, number][] = [];
    // Several members of one commune share its point: they fan out a little so each stays clickable.
    const seen = new Map<string, number>();
    for (const r of rows) {
      if (!r.point) continue;
      const key = r.point.join(",");
      const n = seen.get(key) ?? 0;
      seen.set(key, n + 1);
      const at: [number, number] = [
        r.point[0] + n * 0.012,
        r.point[1] + n * 0.018,
      ];
      points.push(at);
      const chosen = r.id === selected;
      const html = chosen
        ? `<span class="relative block">${PIN("#2b2840", 30)}<span class="absolute left-8 top-0 whitespace-nowrap rounded-lg bg-white px-2.5 py-1 text-[13px] font-black text-encre shadow-infobulle">${esc(r.organisation?.name ?? r.contact.name)}</span></span>`
        : PIN(color, 24);
      const icon = L.divIcon({
        className: "",
        html,
        iconSize: chosen ? [30, 30] : [24, 24],
        iconAnchor: chosen ? [15, 28] : [12, 22],
      });
      L.marker(at, {
        icon,
        keyboard: false,
        title: r.contact.name,
        zIndexOffset: chosen ? 1000 : 0,
      })
        .on("click", () => select.current(r.id))
        .addTo(group);
    }
    if (request?.point) {
      points.push(request.point);
      const html = `<span class="relative block text-prune"><svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M6 21V4M6 4.5h11l-2 4 2 4H6"/></svg><span class="absolute left-6 top-0 whitespace-nowrap rounded-lg bg-prune px-2.5 py-1 text-[13px] font-bold text-white">${esc(request.title)}</span></span>`;
      L.marker(request.point, {
        icon: L.divIcon({
          className: "",
          html,
          iconSize: [22, 22],
          iconAnchor: [6, 21],
        }),
        keyboard: false,
        zIndexOffset: 900,
      }).addTo(group);
    }
    if (points.length === 1) m.setView(points[0]!, 11);
    else if (points.length > 1)
      m.fitBounds(L.latLngBounds(points), { padding: [48, 48], maxZoom: 11 });
  }, [L, rows, selected, color, request]);

  const placed = rows.filter((r) => r.point).length;
  return (
    <div className="relative isolate overflow-hidden rounded-[22px] border border-encre/10 bg-fond-vide">
      <div
        ref={canvas}
        role="group"
        aria-label={`Carte : ${label}`}
        className="carte-leaflet h-[22rem] w-full lg:h-[34rem]"
        data-testid="network-map"
      />
      <div className="pointer-events-none absolute bottom-3 left-3 z-[500] flex flex-col gap-1 rounded-xl bg-white/95 px-3 py-2 text-[13px] text-encre shadow-infobulle">
        <span className="inline-flex items-center gap-2">
          <span dangerouslySetInnerHTML={{ __html: PIN(color, 16) }} />
          {label}
        </span>
        {request && (
          <span className="inline-flex items-center gap-2 text-prune">
            <Icon name="drapeau" size={14} />
            La demande
          </span>
        )}
        {placed < rows.length && (
          <span className="text-texte-discret">
            {rows.length - placed} sans commune connue
          </span>
        )}
      </div>
    </div>
  );
}
