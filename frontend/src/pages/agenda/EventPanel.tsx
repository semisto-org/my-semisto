import { createContext, useContext, useEffect, useId, useRef, useState, type KeyboardEvent, type MouseEvent, type ReactNode } from "react";
import { Link } from "react-router";
import type { Event } from "../../api/agenda";
import { useMe } from "../../api/me";
import { useDeleteMeeting, useMeeting, useMeetingLive, type AgendaPoint, type MeetingPage } from "../../api/meetings";
import { RichText } from "../../components/RichText";
import { PanelSummary } from "../meetings/RecapSummary";
import { longDate, hour, dayOf } from "../../lib/dates";
import { openRecording } from "../../lib/v1";
import { Avatar } from "../../ui/Avatar";
import { Icon, type IconName } from "../../ui/Icon";
import { classesButton, ButtonContent } from "../../ui/Button";
import { ConfirmationModal } from "../../ui/ConfirmationModal";
import { VenueCard } from "./VenueCard";
import { venueToVisit, textDirectionsLink } from "../../lib/directions";
import { PoleChip, poleFromKey } from "../../ui/PoleChip";
import { Skeleton } from "../../ui/Feedback";
import { SideDrawer } from "../../ui/Drawer";

// #381 : un clic (ou Entrée) sur un événement de l'Agenda l'ouvre dans un panneau, sans quitter la semaine.
// Le panneau lit LA PAGE de l'événement (GET /my/meetings/:id) : il ne montre jamais rien que la page ne
// montre pas à la même personne. Un événement sans page (séance vitrine Academy) garde son lien. Le lieu de
// formation du projet, quand il a des coordonnées, s'y montre sur une petite carte (CarteLieu).

// What opened the panel travels with the event: the focus goes back to it on close (Safari and Firefox on macOS do
// not focus a link on a mouse click, so the active element is not enough).
type Open = (e: Event, origin: HTMLElement | null) => void;
const OpenContext = createContext<Open | null>(null);
export const PanelSupplier = OpenContext.Provider;

// The click handler of an event link: a plain click (or Enter) opens the panel, a modified click (new tab) keeps
// the link. Undefined outside the Agenda, or for an event without a page.
export function usePanelClick() {
  const open = useContext(OpenContext);
  return (e: Event) => {
    if (!open || !e.openable) return undefined;
    return (click: MouseEvent<HTMLElement>) => {
      if (click.button !== 0 || click.metaKey || click.ctrlKey || click.shiftKey || click.altKey) return;
      click.preventDefault();
      open(e, click.currentTarget);
    };
  };
}

type Scope = "this" | "following" | "all";

const ROW_CLASS = "flex flex-col gap-1.5";
const LINK_CLASS = "inline-flex items-center gap-1 self-start text-secondaire font-bold text-prune underline-offset-2 hover:underline max-md:min-h-11";
// The footer sticks to the bottom of the drawer, on the panel's own surface.
const FOOTER_CLASS = "sticky bottom-0 z-10 -mx-6 mt-auto flex border-t border-encre/10 bg-surface px-6 py-4";
// The sur-titre role of DESIGN.md (11 px, 900, capitals, letter-spaced).
export const LABEL = "text-sur-titre font-black uppercase tracking-sur-titre text-texte-discret";
// 44 px targets on a phone (the kit button is 38 px).
const TARGET = "max-md:h-11";

// « mardi 15 décembre, 14:00 à 16:30 »: the hours as the grid and the mockup write them (the event page says
// « 14 h 00 », its own format, left as it is). Weekdays stay lowercase in French.
// Two lines, as on the event page header: the day (bold), then the hours (« 09:30 à 16:30 »). No length: the hours say it
// (Michael, 2026-12-16).
function when(e: Event): { jour: string; schedule: string | null } {
  const day = longDate(e.starts_at);
  if (e.all_day) return e.ends_at && dayOf(e.ends_at) > dayOf(e.starts_at) ? { jour: `${day} au ${longDate(e.ends_at)}`, schedule: "Toute la journée" } : { jour: day, schedule: "Toute la journée" };
  if (!e.ends_at) return { jour: day, schedule: hour(e.starts_at) };
  return { jour: day, schedule: `${hour(e.starts_at)} à ${hour(e.ends_at)}` };
}

// A fact of the panel (when, where, visio): an icon in a soft square, then its lines.
function Done({ icon, children }: { icon: IconName; children: ReactNode }) {
  return (
    <div className="flex items-start gap-3">
      <span aria-hidden="true" className="mt-0.5 inline-flex size-9 shrink-0 items-center justify-center rounded-icone bg-canevas text-encre-douce">
        <Icon name={icon} size={18} />
      </span>
      <div className="flex min-w-0 flex-1 flex-col gap-0.5 pt-1.5">{children}</div>
    </div>
  );
}

// A person: their face and first-name-or-full name, in a soft pill.
function Person({ nom: name }: { nom: string }) {
  return (
    <li className="inline-flex items-center gap-1.5 rounded-full bg-canevas py-0.5 pl-0.5 pr-3 text-secondaire text-encre">
      <Avatar name={name} size={24} />
      <span className="truncate">{name}</span>
    </li>
  );
}

export function EventPanel({
  e,
  origin: origin,
  hubName,
  poleLabel,
  onClose,
  onDeleted,
}: {
  e: Event;
  origin: HTMLElement | null;
  hubName: (id: number) => string | null;
  poleLabel: (key: string) => string | undefined;
  onClose: () => void;
  onDeleted: (message: string) => void;
}) {
  const titleId = useId();
  const page = useMeeting(String(e.id), e.hub_id);
  // Le panneau suit la réunion en direct (démarrée, point suivant, terminée).
  useMeetingLive(page.data?.id);
  const me = useMe();
  const m = page.data;
  const hub = hubName(e.hub_id);
  // Edit and delete live in this hub's session; elsewhere, « Voir le détail » opens via the recording door.
  const sameHub = me.data?.current_hub?.id === e.hub_id;
  // A refused delete is said in the footer, above « Voir le détail ».
  const [refusal, setRefusal] = useState<string | null>(null);

  return (
    <SideDrawer titleId={titleId} onClose={onClose} retour={() => (origin?.isConnected ? origin : null)}>
      <article className="flex min-h-full flex-col gap-6 px-6" data-testid="panneau-evenement">
        {/* The header and the footer stay in view: a long ordre du jour scrolls between them. */}
        <header className="sticky top-0 z-10 -mx-6 flex items-start gap-3 border-b border-encre/10 bg-surface px-6 pb-4 pt-6">
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <div className="flex flex-wrap items-center gap-2 text-secondaire text-encre-douce">
              <PoleChip pole={poleFromKey(e.pole)} label={poleLabel(e.pole)} />
              {hub && <span>{hub}</span>}
            </div>
            <h2 id={titleId} className="text-h2 font-black text-encre">
              {e.cancelled && <span className="sr-only">Annulé : </span>}
              <span className={e.cancelled ? "line-through" : undefined}>{e.title}</span>
            </h2>
            {(e.en_cours || e.in_progress_meeting) && !e.cancelled && (
              <p className="m-0 flex items-center gap-2 text-sm font-semibold text-ton-succes" data-testid="panneau-en-cours">
                <span className="agenda-en-cours-point" aria-hidden="true" />
                En cours
              </p>
            )}
          </div>
          <div className="flex shrink-0 items-center gap-1">
            {m && <ActionMenu m={m} e={e} sameHub={sameHub} onDeleted={onDeleted} onRefusal={setRefusal} />}
            <button type="button" onClick={onClose} className={`${classesButton("secondary")} ${TARGET}`} data-testid="panneau-fermer">
              Fermer
            </button>
          </div>
        </header>

        <div className="flex flex-col gap-4 text-courant text-encre" data-testid="panneau-faits">
          <Done icon="agenda">
            <span className="block font-bold first-letter:uppercase">{when(e).jour}</span>
            {when(e).schedule && <span className="text-encre-douce">{when(e).schedule}</span>}
          </Done>
          {m && <VenueDone m={m} />}
        </div>

        {page.isPending && <Skeleton label="Chargement de l'événement" />}
        {page.isError && (
          <p role="alert" className="text-courant text-encre">
            L'événement ne s'ouvre pas ici. Sa page dira pourquoi.
          </p>
        )}
        {m && <Content m={m} />}

        {/* « Voir le détail » takes the whole width; Modifier and Supprimer live in « ··· » (Michael, 2026-12-16). */}
        <footer className={`${FOOTER_CLASS} flex-col gap-3`} data-testid="panneau-pied">
          {refusal && (
            <p role="alert" className="m-0 text-courant font-bold text-alerte">
              {refusal}
            </p>
          )}
          <SeeDetail id={e.id} sameHub={sameHub} />
        </footer>
      </article>
    </SideDrawer>
  );
}

// Same hub: the React event page (`/events/:id`), the route Agenda opens.
// Another hub: `/ouvrir` sets that hub in the session first. The page reads the session hub.
function SeeDetail({ id, sameHub }: { id: number; sameHub: boolean }) {
  const className = `${classesButton("primary")} ${TARGET} w-full`;
  const content = <ButtonContent variant="primary">Voir le détail</ButtonContent>;
  if (sameHub) {
    return (
      <Link to={`/events/${id}`} className={className} data-testid="panneau-detail">
        {content}
      </Link>
    );
  }
  return (
    <a href={openRecording(id)} className={className} data-testid="panneau-detail">
      {content}
    </a>
  );
}

// Where: the place (with « Itinéraire » when there is no training place and its map) and the visio link.
function VenueDone({ m }: { m: MeetingPage }) {
  const visit = !m.training_location ? venueToVisit(m.location) : null;
  return (
    <>
      {m.location && (
        <Done icon="place">
          <span className="break-words">{m.location}</span>
          {/* Sans lieu de formation (et sa carte), l'itinéraire part du texte saisi. */}
          {visit && (
            <a href={textDirectionsLink(visit)} target="_blank" rel="noreferrer noopener" className={LINK_CLASS} data-testid="panneau-itineraire">
              Itinéraire <span aria-hidden="true">↗</span>
              <span className="sr-only"> vers {visit} sur Google Maps (nouvel onglet)</span>
            </a>
          )}
        </Done>
      )}
      {m.video_url && (
        <Done icon="visio">
          <a href={m.video_url} target="_blank" rel="noreferrer noopener" className={LINK_CLASS}>
            Rejoindre la visio <span aria-hidden="true">↗</span>
            <span className="sr-only"> (nouvel onglet)</span>
          </a>
        </Done>
      )}
    </>
  );
}

function Content({ m }: { m: MeetingPage }) {
  return (
    <>
      {m.cancelled && (
        <p className="rounded-icone bg-fond-vide px-3 py-2 text-courant text-encre">
          Annulé{m.cancelled.by ? ` par ${m.cancelled.by}` : ""}.{m.cancelled.reason ? ` ${m.cancelled.reason}` : ""}
        </p>
      )}

      {/* La carte, seulement depuis le lieu de formation du projet (jamais géocodée) : sans lui, le lieu reste du texte.
          S'il diffère du lieu saisi, la carte montre quand même le lieu de formation, écrit en toutes lettres. */}
      {m.training_location && <VenueCard lieu={m.training_location} />}

      {(m.organizers.length > 0 || m.participants.length > 0) && (
        <dl className="m-0 flex flex-col gap-4 text-courant text-encre">
          {m.organizers.length > 0 && (
            <div className={ROW_CLASS}>
              <dt className={LABEL}>Organisé par</dt>
              <dd className="m-0">
                <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0">
                  {m.organizers.map((n) => (
                    <Person key={n} nom={n} />
                  ))}
                </ul>
              </dd>
            </div>
          )}
          {m.participants.length > 0 && (
            <div className={ROW_CLASS}>
              <dt className={LABEL}>{m.participants.length > 1 ? `${m.participants.length} participants` : "1 participant"}</dt>
              <dd className="m-0">
                <ul className="m-0 flex list-none flex-wrap gap-1.5 p-0" aria-label={m.participants.join(", ")} data-testid="panneau-participants">
                  {m.participants.map((n) => (
                    <Person key={n} nom={n} />
                  ))}
                </ul>
              </dd>
            </div>
          )}
        </dl>
      )}

      {m.notes_html && (
        <section aria-labelledby="panneau-notes" className="flex flex-col gap-1.5">
          <h3 id="panneau-notes" className={LABEL}>
            Notes
          </h3>
          <RichText html={m.notes_html} level={4} />
        </section>
      )}

      {/* The minutes' summary (~150 words) when there are minutes, above the agenda (Michael 2026-12-16). */}
      {m.recap_summary && <PanelSummary resume={m.recap_summary} />}

      {/* Réunion only: compact read-only ordre du jour from the same meeting page payload. */}
      {m.meeting_mode && <Agenda points={m.agenda ?? []} />}
    </>
  );
}

function formatMinutes(total: number): string {
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return `${total} min`;
  return m === 0 ? `${h} h` : `${h} h ${String(m).padStart(2, "0")}`;
}

// Compact, read-only agenda for the drawer: titles and durations only, no cover /
// reorder / notes gestures (those stay on the full meeting page).
function Agenda({ points }: { points: AgendaPoint[] }) {
  const total = points.reduce((t, p) => t + (p.duration_minutes ?? 0), 0);
  let number = 0;
  return (
    <section aria-labelledby="panneau-ordre-du-jour" className="flex flex-col gap-1.5" data-testid="panneau-ordre-du-jour">
      <div className="flex items-baseline justify-between gap-3">
        <h3 id="panneau-ordre-du-jour" className={LABEL}>
          Ordre du jour
        </h3>
        {total > 0 && (
          <span className="text-xs font-bold tabular-nums text-texte-discret" data-testid="panneau-ordre-total">
            {points.filter((p) => p.kind === "point").length} points · {formatMinutes(total)}
          </span>
        )}
      </div>
      {points.length === 0 ? (
        <p className="m-0 text-sm text-texte-discret">Pas encore d'ordre du jour.</p>
      ) : (
        <ol className="m-0 flex list-none flex-col p-0" data-testid="panneau-ordre-du-jour-liste">
          {points.map((p) => {
            const processed = p.state === "covered";
            const pause = p.kind === "pause";
            if (!pause) number += 1;
            return (
              <li
                key={p.id}
                className={`flex items-baseline gap-3 border-b border-encre/[0.06] py-2 text-courant last:border-b-0 ${pause ? "italic text-encre-douce" : processed ? "text-texte-discret" : "text-encre"}`}
                data-testid={pause ? "panneau-ordre-pause" : "panneau-ordre-point"}
              >
                <span aria-hidden="true" className="w-5 shrink-0 text-right text-xs font-bold tabular-nums text-texte-discret">
                  {pause ? "" : number}
                </span>
                <span className={`min-w-0 flex-1 break-words ${processed && !pause ? "line-through" : ""}`}>{p.title}</span>
                {p.duration_minutes != null && (
                  <span className="shrink-0 text-xs tabular-nums text-texte-discret">{formatMinutes(p.duration_minutes)}</span>
                )}
              </li>
            );
          })}
        </ol>
      )}
    </section>
  );
}

// « ··· » left of « Fermer » (Michael, 2026-12-16): Modifier and Supprimer, so the footer gives « Voir le détail » the
// whole width. Same menu pattern as the event page's « ··· » (MeetingOrganisation): arrows, Home/End, Échap.
const FOCUS = "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune";
const ITEM = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-encre no-underline hover:bg-survol-liste ${FOCUS}`;
const ITEM_DANGER = `flex min-h-11 w-full items-center rounded-lg px-3 text-left text-[15px] text-alerte no-underline hover:bg-tuile-rose ${FOCUS}`;

function ActionMenu({
  m,
  e,
  sameHub,
  onDeleted,
  onRefusal,
}: {
  m: MeetingPage;
  e: Event;
  sameHub: boolean;
  onDeleted: (message: string) => void;
  onRefusal: (message: string | null) => void;
}) {
  const remove = useDeleteMeeting(m.id);
  const trigger = useRef<HTMLButtonElement>(null);
  const list = useRef<HTMLDivElement>(null);
  const [open, setOpen] = useState(false);
  const [confirm, setConfirm] = useState(false);
  const [reach, setReach] = useState<Scope>("this");
  const canEdit = m.can_write && sameHub;
  const canDelete = Boolean(m.event.can_delete);
  const reaches: [Scope, string][] = [
    ["this", "Cet événement"],
    ["following", "Celui-ci et les suivants"],
    ["all", "Toute la série"],
  ];
  const reachName = useId();
  const idMenu = useId();

  useEffect(() => {
    if (!open) return;
    list.current?.querySelector<HTMLElement>('[role="menuitem"]')?.focus();
    const outside = (ev: globalThis.MouseEvent) => {
      const target = ev.target as Node;
      if (!list.current?.contains(target) && !trigger.current?.contains(target)) setOpen(false);
    };
    document.addEventListener("mousedown", outside);
    return () => document.removeEventListener("mousedown", outside);
  }, [open]);

  if (!canEdit && !canDelete) return null;

  const renderFocus = () => requestAnimationFrame(() => trigger.current?.focus());
  const closeMenu = () => {
    setOpen(false);
    trigger.current?.focus();
  };
  const onKey = (ev: KeyboardEvent<HTMLDivElement>) => {
    const l = [...(list.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])];
    const i = l.indexOf(document.activeElement as HTMLElement);
    const go = (j: number) => {
      ev.preventDefault();
      l[(j + l.length) % l.length]?.focus();
    };
    if (ev.key === "ArrowDown") go(i + 1);
    else if (ev.key === "ArrowUp") go(i - 1);
    else if (ev.key === "Home") go(0);
    else if (ev.key === "End") go(l.length - 1);
    else if (ev.key === "Escape" || ev.key === "Tab") {
      ev.preventDefault();
      ev.stopPropagation(); // Échap closes the menu, not the drawer
      closeMenu();
    }
  };
  const cancel = () => {
    setConfirm(false);
    renderFocus();
  };
  const deleteReally = () => {
    if (remove.isPending) return;
    onRefusal(null);
    const scope = m.event.in_series ? reach : "this";
    remove.mutate(
      { scope, hubId: e.hub_id },
      {
        onSuccess: () => onDeleted(scope === "all" ? "Série supprimée." : "Événement supprimé."),
        onError: () => {
          setConfirm(false);
          onRefusal("La suppression n'a pas abouti. Rien n'a été supprimé.");
          renderFocus();
        },
      },
    );
  };

  return (
    <div className="relative">
      <button
        ref={trigger}
        type="button"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={open ? idMenu : undefined}
        aria-label="Autres actions"
        title="Autres actions"
        onClick={() => setOpen((o) => !o)}
        className={`inline-flex size-[38px] items-center justify-center rounded-lg text-encre-douce hover:bg-survol-liste max-md:size-11 ${FOCUS}`}
        data-testid="panneau-menu"
      >
        <span aria-hidden="true" className="text-xl leading-none tracking-tight">
          ···
        </span>
      </button>
      {open && (
        <div
          ref={list}
          id={idMenu}
          role="menu"
          aria-label="Autres actions"
          onKeyDown={onKey}
          className="absolute right-0 top-full z-20 mt-1 w-56 max-w-[calc(100vw-1rem)] rounded-xl border border-encre/10 bg-white p-1 shadow-lg"
        >
          {canEdit && (
            <Link to={`/events/${m.id}/edit`} role="menuitem" className={ITEM} onClick={() => setOpen(false)} data-testid="panneau-modifier">
              Modifier
            </Link>
          )}
          {canDelete && (
            <button
              type="button"
              role="menuitem"
              className={ITEM_DANGER}
              onClick={() => {
                setOpen(false);
                onRefusal(null);
                setReach("this");
                setConfirm(true);
              }}
              data-testid="panneau-supprimer"
            >
              Supprimer…
            </button>
          )}
        </div>
      )}

      {confirm && (
        <ConfirmationModal
          titre={m.event.in_series ? "Supprimer quoi ?" : "Supprimer cet événement ?"}
          libelle="Supprimer"
          danger
          envoi={remove.isPending}
          onConfirm={deleteReally}
          onCancel={cancel}
          testId="panneau-supprimer-modale"
        >
          {m.event.in_series ? (
            <fieldset className="m-0 flex flex-col gap-1 border-0 p-0">
              <legend className="sr-only">Portée de la suppression</legend>
              {reaches.map(([scope, label]) => (
                <label key={scope} className="flex min-h-11 items-center gap-3 text-courant text-encre">
                  <input type="radio" name={reachName} value={scope} checked={reach === scope} onChange={() => setReach(scope)} className="size-4 accent-prune" />
                  {label}
                </label>
              ))}
            </fieldset>
          ) : (
            <p className="m-0 text-courant text-encre">« {m.title} » sera supprimé.</p>
          )}
        </ConfirmationModal>
      )}
    </div>
  );
}
