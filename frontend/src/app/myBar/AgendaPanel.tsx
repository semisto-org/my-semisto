import { Link } from "react-router";
import type { Evenement, PoleLegende } from "../../api/agenda";
import { useMe } from "../../api/me";
import type { MyBarSummary } from "../../api/myBar";
import { jourDe } from "../../lib/dates";
import { ouvrirRecording } from "../../lib/v1";
import { AvatarStack } from "../../ui/Avatar";
import { Icon } from "../../ui/Icon";
import { groupHeading, meta } from "./Panel";
import { clock, dayHeading, inHowLong, isOngoing, isOver, liveNext } from "./time";

// « Agenda » of the My Bar (mockup MyBarAgenda): « Mon agenda » from today for
// seven days (the events of GET /my/bar). A finished event is greyed and struck
// through; the next one is highlighted, with « Rejoindre » when it has a video
// link. Same hub: React `/events/:id`. Another hub: the /ouvrir door (session hub).

export function AgendaPanel({ summary, now }: { summary: MyBarSummary | undefined; now: Date }) {
  if (!summary) return <p className={`${meta} mt-3`}>Chargement…</p>;
  const today = summary.date;
  const next = liveNext(summary.next_event, now);
  // An event begun before today and still on is announced today.
  const days = new Map<string, Evenement[]>();
  for (const e of summary.events) {
    const day = jourDe(e.starts_at) < today ? today : jourDe(e.starts_at);
    days.set(day, [...(days.get(day) ?? []), e]);
  }
  if (days.size === 0) return <p className="m-0 mt-3 text-courant text-texte-discret">Rien à ton agenda cette semaine.</p>;
  return (
    <div>
      {[...days.entries()].map(([day, events]) => (
        <section key={day} aria-labelledby={`my-bar-day-${day}`}>
          <h3 id={`my-bar-day-${day}`} className={groupHeading}>
            {dayHeading(day, today)}
          </h3>
          <ul className="m-0 list-none p-0">
            {events.map((e) => (
              <EventRow key={e.id} e={e} now={now} next={next?.id === e.id} poles={summary.poles} />
            ))}
          </ul>
        </section>
      ))}
    </div>
  );
}

export function eventStatus(e: Evenement, now: Date, next: boolean): string {
  const place = e.video_url ? "visio" : (e.location ?? "");
  const withPlace = (s: string) => [s, place].filter(Boolean).join(" · ");
  if (e.cancelled) return "Annulé";
  if (e.all_day) return withPlace("Toute la journée");
  if (isOver(e, now)) return withPlace("Terminé");
  if (isOngoing(e, now)) return withPlace("En cours");
  if (next) return withPlace(inHowLong(e.starts_at, now));
  return place;
}

function EventRow({ e, now, next, poles }: { e: Evenement; now: Date; next: boolean; poles: PoleLegende[] }) {
  const me = useMe();
  const over = isOver(e, now) || e.cancelled;
  const color = poles.find((p) => p.key === e.pole)?.color ?? "var(--color-prune)";
  const memeHub = me.data?.current_hub?.id === e.hub_id;
  const titleClass = `block truncate text-courant font-bold text-encre no-underline hover:underline focus-visible:outline-2 focus-visible:outline-prune ${over ? "line-through" : ""}`;
  const status = eventStatus(e, now, next);
  return (
    <li
      data-testid="my-bar-event"
      data-state={over ? "over" : next ? "next" : "later"}
      className={`flex min-h-11 items-center gap-3 rounded-menu px-2.5 py-2 ${next ? "bg-tuile-pousse/60" : ""}`}
    >
      <span className="w-[46px] flex-none text-secondaire font-black tabular-nums">{e.all_day ? "" : clock(e.starts_at)}</span>
      {/* A past or cancelled event dims its tint, never its text (DESIGN.md, « Agenda »). */}
      <span aria-hidden="true" className={`w-1 flex-none self-stretch rounded ${over ? "opacity-35" : ""}`} style={{ background: color }} />
      <span className="min-w-0 flex-1">
        {e.openable && memeHub ? (
          <Link to={`/events/${e.id}`} className={titleClass}>
            {e.title}
          </Link>
        ) : e.openable ? (
          <a href={ouvrirRecording(e.id)} className={titleClass}>
            {e.title}
          </a>
        ) : e.website_url ? (
          <a href={e.website_url} target="_blank" rel="noreferrer noopener" className={titleClass}>
            {e.title}
          </a>
        ) : (
          <b className={`block truncate text-courant font-bold ${over ? "line-through" : ""}`}>{e.title}</b>
        )}
        {over && <span className="sr-only">{e.cancelled ? "(annulé)" : "(terminé)"}</span>}
        {status && <small className={meta}>{status}</small>}
      </span>
      {next && e.video_url && (
        <a
          href={e.video_url}
          target="_blank"
          rel="noreferrer noopener"
          className="inline-flex min-h-11 flex-none items-center gap-1.5 rounded-full bg-vert-action px-3 text-xs font-bold text-white no-underline hover:bg-vert-action-fort focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
        >
          <Icon name="visio" size={14} />
          Rejoindre
          <span className="sr-only"> la visio « {e.title} »</span>
        </a>
      )}
      {!next && e.organizers.length > 0 && <AvatarStack names={e.organizers} size={22} max={2} />}
    </li>
  );
}
