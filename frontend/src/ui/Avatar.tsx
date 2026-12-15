import { createContext, useContext, useState } from "react";

// Deux initiales tirées du nom complet (comme la v1) : « Léa Martin » → « LM ».
export function initials(name: string | null | undefined): string {
  const words = (name ?? "").trim().split(/\s+/).filter(Boolean);
  if (words.length === 0) return "?";
  const premier = words[0] ?? "";
  const dernier = words.length > 1 ? (words[words.length - 1] ?? "") : "";
  const first = premier[0] ?? "";
  const last = dernier ? (dernier[0] ?? "") : (premier[1] ?? "");
  return (first + last).toUpperCase();
}

// La couleur d'une personne (DESIGN.md, « Avatars ») : toujours la même pour un
// même nom, tirée des teintes des maquettes ; toutes portent le blanc à 4,5:1 au moins.
const COULEURS = [1, 2, 3, 4, 5, 6, 7].map((n) => `var(--color-avatar-${n})`);

export function couleurDe(name: string): string {
  let h = 0;
  for (const c of name) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  return COULEURS[h % COULEURS.length] ?? "var(--color-avatar-1)";
}

// Name → photo path, provided by the team app (app/Visages.tsx). Outside it
// (tests, the design system page) nobody has a photo.
export const VisagesContext = createContext<(name: string) => string | undefined>(() => undefined);

// Initials on the person's colour, never square. With `src`, the photo covers
// the disc (v1 `shared/avatar`); on load error the initials stay underneath.
// `present` adds the green ring (online). Decorative by default: the name is
// almost always written beside it. `annoncer` makes it spoken (role img) when
// the avatar stands alone. `outline`: the 2 px surface ring around the disc;
// off where the host draws its own border (the rail).
export function Avatar({
  name,
  size = 36,
  color,
  src,
  present = false,
  annoncer = false,
  outline = true,
}: {
  name: string;
  size?: number;
  color?: string;
  src?: string | null;
  present?: boolean;
  annoncer?: boolean;
  outline?: boolean;
}) {
  // An explicit `src` wins (null: known to have no photo); without one, the
  // photo is looked up by name among the hub's faces.
  const trouver = useContext(VisagesContext);
  const photo = src === undefined ? trouver(name) : src;
  // A photo that fails to load leaves the initials; a new address tries again.
  const [echec, setEchec] = useState<string | null>(null);
  return (
    <span
      className="relative inline-flex shrink-0 items-center justify-center overflow-hidden rounded-full font-black tracking-normal text-white"
      style={{
        width: size,
        height: size,
        fontSize: Math.round(size * 0.38),
        background: color ?? couleurDe(name),
        boxShadow: present ? "0 0 0 2px var(--color-surface), 0 0 0 4px var(--color-vert-action)" : outline ? "0 0 0 2px var(--color-surface)" : undefined,
      }}
      {...(annoncer ? { role: "img", "aria-label": name } : { "aria-hidden": true })}
      title={name}
    >
      {initials(name)}
      {photo && echec !== photo ? (
        <img
          src={photo}
          alt=""
          className="absolute inset-0 h-full w-full object-cover"
          loading="lazy"
          decoding="async"
          onError={() => setEchec(photo)}
        />
      ) : null}
    </span>
  );
}

// Trois visages, puis « +N ». Le nombre total se lit en entier. `total`: everyone involved when only some names
// are known (an agenda event knows its organizers by name and counts its participants).
export function AvatarStack({ names, max = 3, size = 26, total }: { names: string[]; max?: number; size?: number; total?: number }) {
  const visibles = names.slice(0, max);
  const reste = Math.max(names.length, total ?? 0) - visibles.length;
  return (
    <span className="inline-flex" role="img" aria-label={names.join(", ")}>
      {visibles.map((n, i) => (
        <span key={`${n}-${i}`} className={i > 0 ? "-ml-[3px]" : ""} aria-hidden="true">
          <Avatar name={n} size={size} />
        </span>
      ))}
      {reste > 0 && (
        <span
          aria-hidden="true"
          className="-ml-[3px] inline-flex items-center justify-center rounded-full bg-encre font-black text-white"
          style={{ width: size, height: size, fontSize: Math.round(size * 0.38), boxShadow: "0 0 0 2px var(--color-surface)" }}
        >
          +{reste}
        </span>
      )}
    </span>
  );
}
