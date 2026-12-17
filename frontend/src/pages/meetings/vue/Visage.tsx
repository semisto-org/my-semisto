import { useContext, useState } from "react";
import { initials, VisagesContext } from "../../../ui/Avatar";

// The meeting view's faces (mock-up « Vue réunion en cours »): ink initials on a
// pastel tint, always the same tint for the same name. A photo covers the disc
// when the hub has one. `bague` draws the 2 px ring in the host's colour (the
// dark top bar, a selected chip); `absent` is the dashed « pas encore là » disc.
const TEINTES = ["#e6e3f3", "#dfe8b8", "#fbe9b7", "#f6d9d6", "#dbe6f0", "#eef1c4", "#fde7c2"];

export function teinteDe(name: string): string {
  let h = 0;
  for (const c of name) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  return TEINTES[h % TEINTES.length] ?? TEINTES[0]!;
}

export function Visage({
  name,
  size = 28,
  bague,
  absent = false,
}: {
  name: string;
  size?: number;
  bague?: string;
  absent?: boolean;
}) {
  const trouver = useContext(VisagesContext);
  const photo = trouver(name);
  const [echec, setEchec] = useState<string | null>(null);
  return (
    <span
      aria-hidden
      title={name}
      className="relative inline-grid shrink-0 place-items-center overflow-hidden rounded-full font-black"
      style={{
        width: size,
        height: size,
        fontSize: Math.max(9, Math.round(size * 0.36)),
        color: absent ? "#cfcbe0" : "var(--color-encre)",
        background: absent ? "var(--color-encre)" : teinteDe(name),
        border: absent ? "1.5px dashed #8a879c" : bague ? `2px solid ${bague}` : undefined,
      }}
    >
      {initials(name)}
      {photo && !absent && echec !== photo ? (
        <img src={photo} alt="" loading="lazy" decoding="async" onError={() => setEchec(photo)} className="absolute inset-0 h-full w-full object-cover" />
      ) : null}
    </span>
  );
}

export function Visages({ names, max = 3, size = 26 }: { names: string[]; max?: number; size?: number }) {
  const vus = names.slice(0, max);
  const reste = names.length - vus.length;
  return (
    <span className="inline-flex items-center" title={names.join(", ")}>
      <span className="sr-only">{names.join(", ")}</span>
      {vus.map((n, i) => (
        <span key={n} className={i ? "-ml-1.5" : ""}>
          <Visage name={n} size={size} bague="#fff" />
        </span>
      ))}
      {reste > 0 && <span className="ml-1 text-xs font-bold text-texte-discret">+{reste}</span>}
    </span>
  );
}
