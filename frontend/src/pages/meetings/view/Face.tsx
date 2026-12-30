import { useContext, useState } from "react";
import { initial, FacesContext } from "../../../ui/Avatar";

// The meeting view's faces (mock-up « Vue réunion en cours »): ink initials on a
// pastel tint, always the same tint for the same name. A photo covers the disc
// when the hub has one. `bague` draws the 2 px ring in the host's colour (the
// dark top bar, a selected chip); `absent` is the dashed « pas encore là » disc.
const TINTS = ["#e6e3f3", "#dfe8b8", "#fbe9b7", "#f6d9d6", "#dbe6f0", "#eef1c4", "#fde7c2"];

export function tintOf(name: string): string {
  let h = 0;
  for (const c of name) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  return TINTS[h % TINTS.length] ?? TINTS[0]!;
}

export function Face({
  name,
  size = 28,
  ring,
  absent = false,
}: {
  name: string;
  size?: number;
  ring?: string;
  absent?: boolean;
}) {
  const find = useContext(FacesContext);
  const photo = find(name);
  const [failure, setFailure] = useState<string | null>(null);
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
        background: absent ? "var(--color-encre)" : tintOf(name),
        border: absent ? "1.5px dashed #8a879c" : ring ? `2px solid ${ring}` : undefined,
      }}
    >
      {initial(name)}
      {photo && !absent && failure !== photo ? (
        <img src={photo} alt="" loading="lazy" decoding="async" onError={() => setFailure(photo)} className="absolute inset-0 h-full w-full object-cover" />
      ) : null}
    </span>
  );
}

export function Faces({ names, max = 3, size = 26 }: { names: string[]; max?: number; size?: number }) {
  const seen = names.slice(0, max);
  const remainder = names.length - seen.length;
  return (
    <span className="inline-flex items-center" title={names.join(", ")}>
      <span className="sr-only">{names.join(", ")}</span>
      {seen.map((n, i) => (
        <span key={n} className={i ? "-ml-1.5" : ""}>
          <Face name={n} size={size} ring="#fff" />
        </span>
      ))}
      {remainder > 0 && <span className="ml-1 text-xs font-bold text-texte-discret">+{remainder}</span>}
    </span>
  );
}
