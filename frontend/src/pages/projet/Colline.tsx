import { useRef, type PointerEvent as PointerReact } from "react";

// Mini-colline partagée par le rapport « Collines » du hub (ex-visualisation
// du Hill Chart projet, retiré de l'outil Tâches). Courbe v1 : smoothstep,
// plate aux deux bouts.

export function hauteurColline(position: number): number {
  const p = Math.min(100, Math.max(0, position));
  const t = (p <= 50 ? p : 100 - p) / 50;
  return 3 * t ** 2 - 2 * t ** 3;
}
const yColline = (position: number) => 48 - hauteurColline(position) * 44;
const COURBE = Array.from({ length: 51 }, (_, i) => `${i * 2},${yColline(i * 2).toFixed(2)}`).join(" ");

type PointDessine = { id: number; position: number; label: string; couleur: string };

export function Colline({
  points,
  compact = false,
  onDeplacer,
}: {
  points: PointDessine[];
  compact?: boolean;
  onDeplacer?: (id: number, position: number) => void;
}) {
  const piste = useRef<HTMLDivElement>(null);
  const deplacer = (e: PointerReact<HTMLElement>, id: number) => {
    if (!onDeplacer || !piste.current) return;
    const r = piste.current.getBoundingClientRect();
    if (r.width === 0) return;
    onDeplacer(id, Math.round(Math.min(100, Math.max(0, ((e.clientX - r.left) / r.width) * 100))));
  };
  return (
    <div className={`relative w-full ${compact ? "pt-1" : "pt-8"}`}>
      <div ref={piste} className={`relative w-full ${compact ? "h-20" : "h-40 sm:h-44"}`} data-testid="hill-plot">
        <svg viewBox="0 0 100 54" preserveAspectRatio="none" className="absolute inset-0 h-full w-full text-encre/20" aria-hidden="true">
          <line x1="0" y1="48" x2="100" y2="48" stroke="currentColor" strokeWidth="1" vectorEffect="non-scaling-stroke" />
          <line x1="50" y1="5" x2="50" y2="48" stroke="currentColor" strokeWidth="1" strokeDasharray="4 4" vectorEffect="non-scaling-stroke" />
          <polyline points={COURBE} fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
        </svg>
        {points.map((pt) => {
          const p = Math.min(100, Math.max(0, pt.position));
          const top = `${((yColline(p) / 54) * 100).toFixed(3)}%`;
          const ancre = p < 20 ? "translate-x-0 items-start" : p > 80 ? "-translate-x-full items-end" : "-translate-x-1/2 items-center";
          return (
            <div key={pt.id}>
              {!compact && (
                <div className={`pointer-events-none absolute flex -translate-y-full flex-col ${ancre}`} style={{ left: `${p}%`, top }}>
                  <span className="max-w-36 truncate text-xs font-medium text-encre-douce">{pt.label}</span>
                  <span className="h-2.5 w-px bg-piste-switch" aria-hidden="true" />
                </div>
              )}
              <span
                data-testid="hill-dot"
                data-position={p}
                title={pt.label}
                aria-hidden="true"
                onPointerDown={
                  onDeplacer
                    ? (e) => {
                        e.currentTarget.setPointerCapture?.(e.pointerId);
                        deplacer(e, pt.id);
                      }
                    : undefined
                }
                onPointerMove={onDeplacer ? (e) => e.buttons === 1 && deplacer(e, pt.id) : undefined}
                className={`absolute block -translate-x-1/2 -translate-y-1/2 rounded-full ring-2 ring-white ${compact ? "h-2.5 w-2.5" : "h-3.5 w-3.5"} ${onDeplacer ? "cursor-grab touch-none" : ""}`}
                style={{ left: `${p}%`, top, backgroundColor: pt.couleur }}
              />
            </div>
          );
        })}
      </div>
      {!compact && (
        <div className="mt-1 flex justify-around text-xs text-texte-discret" aria-hidden="true">
          <span>On défriche les inconnues</span>
          <span>On met en œuvre</span>
        </div>
      )}
    </div>
  );
}
