import type { CSSProperties, MouseEventHandler, ReactNode, Ref } from "react";
import { AvatarStack } from "./Avatar";
import type { Pole } from "./PoleChip";

// One event of the agenda (DESIGN.md, « Agenda », `AgendaEvent`): soft pastel fill (--teinte) with a solid left
// accent bar in the pole's strong colour (--contour), rounded card, no outer border. Its height is its duration
// (set by the grid); `taille` says what fits: `compact` the title and the hour on one line (all-day strip too),
// `normal` title, hour and place, `grand` (68 px and up) the faces too.
// `ongoing`: a green ring, plus a pulsing green circle beside the title (static under prefers-reduced-motion).
// `inProgressMeeting`: the same circle when the meeting was started and not finished, without the ring
// (an all-day bar stays quiet).
// `past`: the tint and accent fade, never the text. `cancelled`: the title struck through on a plain background,
// hatching outside the title. `archived` (its project is archived): faded like `past`, and says so in words.
// The accessible name (`label`) carries what the colour and the layout say.

export type EventSize = "compact" | "normal" | "grand";

type Props = {
  titre: string;
  // Omitted on all-day pills in the week header: title alone is enough; aria-label still carries « journée ».
  heure?: string;
  lieu?: string | null;
  pole: Pole;
  taille?: EventSize;
  personnes?: string[];
  // Everyone involved, when more than the faces shown (« +N »).
  total?: number;
  ongoing?: boolean;
  // Meeting started and not finished. The circle, without the time-window ring.
  inProgressMeeting?: boolean;
  past?: boolean;
  cancelled?: boolean;
  archived?: boolean;
  label: string;
  href?: string;
  target?: string;
  onClick?: MouseEventHandler<HTMLElement>;
  // Tooltip. The accessible name stays `label`.
  title?: string;
  // false: the browser must not drag the link as a URL (the week grid moves it by pointer instead).
  draggable?: boolean;
  elementRef?: Ref<HTMLAnchorElement & HTMLButtonElement>;
  className?: string;
  style?: CSSProperties;
  children?: ReactNode;
};

export function AgendaEvent({
  titre: heading,
  heure: hour,
  lieu: venue,
  pole,
  taille: size = "normal",
  personnes: people = [],
  total,
  ongoing = false,
  inProgressMeeting = false,
  past = false,
  cancelled = false,
  archived = false,
  label,
  href,
  target,
  onClick,
  title,
  draggable,
  elementRef,
  className = "",
  style,
}: Props) {
  const meta = "truncate opacity-80";
  const inProgress = ongoing && !cancelled;
  const meeting = inProgressMeeting && !cancelled;
  const pointInProgress = inProgress || meeting ? <span className="agenda-en-cours-point" aria-hidden="true" data-testid="agenda-en-cours" /> : null;
  const content = (
    <>
      {size === "compact" ? (
        <span className="flex min-w-0 items-center gap-1.5">
          {pointInProgress}
          <b className={`min-w-0 truncate font-bold ${cancelled ? "line-through" : ""}`} data-agenda-title>
            {heading}
          </b>
          {hour ? <span className={`flex-none tabular-nums ${meta}`}>{hour}</span> : null}
          {archived && <span className={`flex-none ${meta}`}>· archivé</span>}
        </span>
      ) : (
        <>
          <span className="flex min-w-0 items-center gap-1.5">
            {pointInProgress}
            <b className={`min-w-0 truncate font-bold ${cancelled ? "line-through" : ""}`} data-agenda-title>
              {heading}
            </b>
          </span>
          {(hour || venue) && (
            <span className={`block ${meta}`}>
              {hour ? <span className="tabular-nums">{hour}</span> : null}
              {hour && venue ? ` · ${venue}` : venue ? venue : ""}
            </span>
          )}
          {archived && <span className={`block ${meta}`}>Projet archivé</span>}
        </>
      )}
      {size === "grand" && people.length > 0 && (
        <span className="mt-auto pt-1 pb-1" aria-hidden="true">
          <AvatarStack names={people} total={total} size={22} />
        </span>
      )}
    </>
  );
  const classes = `agenda-evenement flex h-full w-full min-w-0 flex-col overflow-hidden rounded-md pl-2.5 pr-2 text-left text-secondaire leading-tight no-underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune ${size === "compact" ? "justify-center py-0" : "py-1"} ${className}`;
  const attributes = {
    className: classes,
    "aria-label": label,
    "data-ongoing": inProgress ? "true" : undefined,
    "data-ongoing-meeting": meeting ? "true" : undefined,
    "data-past": past || archived ? "true" : undefined,
    "data-archived": archived ? "true" : undefined,
    "data-cancelled": cancelled ? "true" : undefined,
    style: {
      "--teinte": `var(--color-pole-${pole}-teinte)`,
      "--contour": `var(--color-pole-${pole}-fort)`,
      "--texte": `var(--color-pole-${pole}-texte)`,
      ...style,
    } as CSSProperties,
  };
  if (href)
    return (
      <a {...attributes} href={href} title={title} draggable={draggable} target={target} rel={target ? "noreferrer noopener" : undefined} onClick={onClick} ref={elementRef}>
        {content}
      </a>
    );
  if (onClick)
    return (
      <button {...attributes} type="button" onClick={onClick} ref={elementRef}>
        {content}
      </button>
    );
  return (
    <span {...attributes} role="group">
      {content}
    </span>
  );
}
