import { useMemo } from "react";
import type { Outline } from "../../../api/mapRooms";

// The shape of a place, as it was drawn on its map in Terranova.

type Point = [number, number];

function rings(outline: Outline): Point[][] {
  const found: Point[][] = [];
  const visit = (node: unknown) => {
    if (!Array.isArray(node) || !Array.isArray(node[0])) return;
    if (typeof (node[0] as unknown[])[0] === "number") found.push(node as Point[]);
    else node.forEach(visit);
  };
  visit(outline?.coordinates);
  return found;
}

// North up, in a square of 100, metres kept in proportion.
function frame(shape: Point[][], extra: Point[] = []) {
  const points = [...shape.flat(), ...extra];
  if (points.length === 0) return null;
  const xs = points.map((p) => p[0]);
  const ys = points.map((p) => p[1]);
  const [west, east, south, north] = [Math.min(...xs), Math.max(...xs), Math.min(...ys), Math.max(...ys)];
  const squeeze = Math.cos(((south + north) / 2) * (Math.PI / 180));
  const size = Math.max((east - west) * squeeze, north - south) || 0.0005;
  const left = 50 - ((east - west) * squeeze * 50) / size;
  const top = 50 - ((north - south) * 50) / size;
  return ([lng, lat]: Point): Point => [left + ((lng - west) * squeeze * 100) / size, top + ((north - lat) * 100) / size];
}

const path = (shape: Point[][], place: (p: Point) => Point) =>
  shape
    .map(
      (ring) =>
        `M${ring
          .map((p) =>
            place(p)
              .map((n) => n.toFixed(1))
              .join(" "),
          )
          .join("L")}Z`,
    )
    .join("");

// The tile of a project in the list and above its discussion. Nobody drew the
// place yet: a dashed circle.
export function MapTile({ outline, size = 20 }: { outline: Outline; size?: 20 | 32 }) {
  const d = useMemo(() => {
    const shape = rings(outline);
    const place = frame(shape);
    return place && path(shape, place);
  }, [outline]);
  return (
    <span
      aria-hidden="true"
      className={`inline-flex flex-none items-center justify-center bg-pole-heroes-teinte text-pole-heroes-fort ${size === 32 ? "h-8 w-8 rounded-icone" : "h-5 w-5 rounded-md"}`}
    >
      <svg
        viewBox="-8 -8 116 116"
        className={size === 32 ? "h-5 w-5" : "h-3.5 w-3.5"}
        fill="currentColor"
        fillOpacity="0.22"
        stroke="currentColor"
        strokeWidth="9"
        strokeLinejoin="round"
      >
        {d ? <path d={d} fillRule="evenodd" /> : <circle cx="50" cy="50" r="40" strokeDasharray="22 16" />}
      </svg>
    </span>
  );
}

export type SpokenPlace = { messageId: number; number: number; location: Point; label: string };

// The place, with the spots its messages are pinned to.
export function SketchSeats({
  name,
  outline,
  places: seats,
  onOpen,
}: {
  name: string;
  outline: Outline;
  places: SpokenPlace[];
  onOpen: (messageId: number) => void;
}) {
  const shape = useMemo(() => rings(outline), [outline]);
  const place = frame(
    shape,
    seats.map((p) => p.location),
  );
  if (!place) return null;
  return (
    <div className="relative aspect-[4/3] w-full rounded-ligne bg-canevas">
      <div className="absolute inset-y-5 left-1/2 aspect-square -translate-x-1/2">
        <svg
          viewBox="0 0 100 100"
          role="img"
          aria-label={`Le contour de ${name}`}
          className="h-full w-full overflow-visible fill-tuile-pousse stroke-pole-heroes-fort"
          strokeLinejoin="round"
        >
          {shape.length > 0 && <path d={path(shape, place)} fillRule="evenodd" vectorEffect="non-scaling-stroke" strokeWidth="1.75" />}
        </svg>
        {seats.map((spot) => {
          const [x, y] = place(spot.location);
          return (
            <button
              key={spot.messageId}
              type="button"
              onClick={() => onOpen(spot.messageId)}
              aria-label={`Endroit ${spot.number}, ${spot.label} : voir le message`}
              className="absolute -translate-x-1/2 -translate-y-1/2 rounded-full p-1 focus-visible:outline-2 focus-visible:outline-prune"
              style={{ left: `${x}%`, top: `${y}%` }}
            >
              <NumberPin n={spot.number} />
            </button>
          );
        })}
      </div>
    </div>
  );
}

export const NumberPin = ({ n }: { n: number }) => (
  <span
    aria-hidden="true"
    className="flex h-5 w-5 flex-none items-center justify-center rounded-full bg-pole-heroes-fort text-[11px] font-black text-white ring-2 ring-white"
  >
    {n}
  </span>
);
