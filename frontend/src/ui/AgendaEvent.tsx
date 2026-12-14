import type { CSSProperties, MouseEventHandler, ReactNode, Ref } from "react";
import { AvatarStack } from "./Avatar";
import type { Pole } from "./PoleChip";

// One event of the agenda (DESIGN.md, « Agenda », `AgendaEvent`): the pole's tint with a thin outline in its strong
// colour, never a one-sided stripe. Its height is its duration (set by the grid); `taille` says what fits:
// `compact` the title and the hour on one line, `normal` title, hour and place, `grand` (68 px and up) the faces too.
// `ongoing`: a green ring that breathes two cycles then stays (no breathing under prefers-reduced-motion).
// `past`: the tint and outline fade, never the text. `cancelled`: the title struck through on a plain background,
// hatching outside the title. `archived` (its project is archived): faded like `past`, and says so in words.
// The accessible name (`label`) carries what the colour and the layout say.

export type TailleEvenement = "compact" | "normal" | "grand";

type Props = {
  titre: string;
  heure: string;
  lieu?: string | null;
  pole: Pole;
  taille?: TailleEvenement;
  personnes?: string[];
  // Everyone involved, when more than the faces shown (« +N »).
  total?: number;
  ongoing?: boolean;
  past?: boolean;
  cancelled?: boolean;
  archived?: boolean;
  label: string;
  href?: string;
  target?: string;
  onClick?: MouseEventHandler<HTMLElement>;
  elementRef?: Ref<HTMLAnchorElement & HTMLButtonElement>;
  className?: string;
  style?: CSSProperties;
  children?: ReactNode;
};

export function AgendaEvent({
  titre,
  heure,
  lieu,
  pole,
  taille = "normal",
  personnes = [],
  total,
  ongoing = false,
  past = false,
  cancelled = false,
  archived = false,
  label,
  href,
  target,
  onClick,
  elementRef,
  className = "",
  style,
}: Props) {
  const contenu = (
    <>
      {taille === "compact" ? (
        <span className="flex min-w-0 items-baseline gap-1.5">
          <b className={`min-w-0 truncate font-bold ${cancelled ? "line-through" : ""}`} data-agenda-titre>
            {titre}
          </b>
          <span className="flex-none tabular-nums text-encre-douce">{heure}</span>
          {archived && <span className="flex-none text-encre-douce">· archivé</span>}
        </span>
      ) : (
        <>
          <b className={`block truncate font-bold ${cancelled ? "line-through" : ""}`} data-agenda-titre>
            {titre}
          </b>
          <span className="block truncate text-encre-douce">
            <span className="tabular-nums">{heure}</span>
            {lieu ? ` · ${lieu}` : ""}
          </span>
          {archived && <span className="block truncate text-encre-douce">Projet archivé</span>}
        </>
      )}
      {taille === "grand" && personnes.length > 0 && (
        <span className="mt-auto pt-1" aria-hidden="true">
          <AvatarStack names={personnes} total={total} size={22} />
        </span>
      )}
    </>
  );
  const classes = `agenda-evenement flex h-full w-full min-w-0 flex-col overflow-hidden rounded-icone px-2 py-1 text-left text-secondaire leading-tight text-encre no-underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${taille === "compact" ? "justify-center py-0" : ""} ${className}`;
  const attributs = {
    className: classes,
    "aria-label": label,
    "data-ongoing": ongoing && !cancelled ? "true" : undefined,
    "data-past": past || archived ? "true" : undefined,
    "data-archived": archived ? "true" : undefined,
    "data-cancelled": cancelled ? "true" : undefined,
    style: { "--teinte": `var(--color-pole-${pole}-teinte)`, "--contour": `var(--color-pole-${pole}-fort)`, ...style } as CSSProperties,
  };
  if (href)
    return (
      <a {...attributs} href={href} target={target} rel={target ? "noreferrer noopener" : undefined} onClick={onClick} ref={elementRef}>
        {contenu}
      </a>
    );
  if (onClick)
    return (
      <button {...attributs} type="button" onClick={onClick} ref={elementRef}>
        {contenu}
      </button>
    );
  return (
    <span {...attributs} role="group">
      {contenu}
    </span>
  );
}
