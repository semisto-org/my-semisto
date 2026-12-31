import type { RefObject } from "react";
import type { Agenda as AgendaData, Leave, Event } from "../../api/agenda";
import { addDays, addMonth, dayOf } from "../../lib/dates";
import { EventLink } from "./EventLink";

// The « Année » view (asked for at the Semisto Day of 18/12/2026: « une vue d'ensemble de l'année, accessible à tous »).
// One continuous list on a single sheet, January to December, the month in the margin. The API serves the whole
// civil year without the meetings that come back every month or more often (`periode=annee`), so what remains are
// the year's highlights: Semisto Days, fest, fairs, sessions. Several dates of the same event in one month
// (a session's séances) fold into one line.

const NAMES = ["Janvier", "Février", "Mars", "Avril", "Mai", "Juin", "Juillet", "Août", "Septembre", "Octobre", "Novembre", "Décembre"];
const SHORT_NAMES = ["janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc."];
// Beyond a weekly event (five dates in a month), the line counts its dates instead of listing them.
const MAX_DATES = 5;

type Row = { key: string; e: Event; days: [string, string][] };

function daysOf(e: Event): [string, string] {
  const from = dayOf(e.starts_at);
  const to = e.ends_at ? dayOf(e.ends_at) : from;
  return [from, to < from ? from : to];
}

// « 5 », « 11 au 19 », « 28 févr. au 3 mars » (an event spilling over a month names both months).
function date(iso: string, month: string, withMonth: boolean): string {
  const day = String(Number(iso.slice(8, 10)));
  // No-break spaces: in the narrow date column, a day never leaves its month (« 30 déc. / au 2 janv. »).
  return withMonth || iso.slice(0, 7) !== month ? `${day}\u00a0${SHORT_NAMES[Number(iso.slice(5, 7)) - 1]}` : day;
}

export function dateLabel(days: [string, string][], month: string): string {
  if (days.length > MAX_DATES) return `${days.length} dates`;
  return days
    .map(([from, to]) => {
      if (from === to) return date(from, month, false);
      const overflowed = from.slice(0, 7) !== month || to.slice(0, 7) !== month;
      return `${date(from, month, overflowed)} au\u00a0${date(to, month, overflowed)}`;
    })
    .join(", ");
}

// The month's lines: the events starting in the month, grouped by title, project and pole (a session's séances).
// An event spilling over two months is listed once, where it starts; January also takes what began the year before.
// The line opens its next date still to come (today included), or the first one once all are past.
export function monthRows(events: Event[], month: string, today: string): Row[] {
  const start = `${month}-01`;
  const end = addDays(addMonth(start, 1), -1);
  const groups = new Map<string, Row>();
  const byDate = [...events].sort((a, b) => a.starts_at.localeCompare(b.starts_at) || a.id - b.id);
  for (const e of byDate) {
    const [from, to] = daysOf(e);
    const startedBefore = from < start && !month.endsWith("-01");
    if (from > end || to < start || startedBefore) continue;
    const key = `${e.project_id}|${e.pole}|${e.title}|${e.cancelled ? "x" : ""}`;
    const row = groups.get(key);
    if (row) {
      if (daysOf(row.e)[1] < today && to >= today) row.e = e;
      row.days.push([from, to]);
    } else groups.set(key, { key: key, e, days: [[from, to]] });
  }
  // A Map keeps insertion order: the lines stay sorted by their first date.
  return [...groups.values()];
}

function monthHolidays(holidays: Leave[], month: string): Leave[] {
  const start = `${month}-01`;
  const end = addDays(addMonth(start, 1), -1);
  const seen = new Set<string>();
  return holidays.filter((c) => {
    const key = `${c.from}|${c.until}|${c.label ?? ""}`;
    if (c.from > end || c.until < start || seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

export function Year({
  year: year,
  data,
  events: events,
  today: today,
  hubName,
  currentMonth,
  onOpenMonth,
}: {
  year: string;
  // null while the year loads: the twelve months are already there, with pale bars instead of their lines.
  data: AgendaData | null;
  events: Event[];
  today: string;
  hubName: (id: number) => string | null;
  // Set on the current month's section, for the page to open the year there.
  currentMonth: RefObject<HTMLElement | null>;
  onOpenMonth: (firstDay: string) => void;
}) {
  const poleOf = (e: Event) => data?.poles.find((p) => p.key === e.pole);
  return (
    <div className="flex flex-col gap-3">
      <p role="status" className="sr-only">
        {data ? "" : "Chargement de l'agenda…"}
      </p>
      <p className="m-0 text-sm text-texte-discret">Les temps forts de l'année, sans les réunions qui reviennent chaque semaine ou chaque mois.</p>
      <div className="rounded-carte bg-surface px-4 shadow-carte-douce md:px-6" aria-busy={!data} data-testid="agenda-annee">
        {NAMES.map((name, i) => {
          const month = `${year}-${String(i + 1).padStart(2, "0")}`;
          const rows = monthRows(events, month, today);
          const holidays = monthHolidays(data?.holidays ?? [], month);
          const current = today.slice(0, 7) === month;
          return (
            <section key={month} ref={current ? currentMonth : undefined} aria-label={`${name} ${year}`} className="grid scroll-mt-6 gap-x-6 gap-y-2.5 border-t border-encre/10 py-4 first:border-t-0 md:grid-cols-[13rem_minmax(0,1fr)]">
              <div className="flex flex-col items-start gap-1.5">
                <h2 tabIndex={current ? -1 : undefined} className="m-0 flex items-center gap-2 text-h2 font-black text-encre focus:outline-none">
                  <button
                    type="button"
                    onClick={() => onOpenMonth(`${month}-01`)}
                    className="relative rounded text-left after:absolute after:-inset-x-2 after:-inset-y-2.5 hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
                  >
                    {name}
                    <span className="sr-only"> {year}, ouvrir le mois</span>
                  </button>
                  {current && <span className="rounded-full bg-prune px-2 py-px text-pastille font-bold text-white">Ce mois-ci</span>}
                </h2>
                {holidays.map((c) => (
                  <p key={`${c.from}${c.until}${c.label ?? ""}`} className="m-0 rounded-md bg-bande-conge px-2 py-1 text-xs text-encre-douce">
                    {c.label ?? "Congé scolaire"} · <span className="whitespace-nowrap">{dateLabel([[c.from, c.until]], month)}</span>
                  </p>
                ))}
              </div>
              {!data ? (
                <div aria-hidden="true" className="flex flex-col gap-[9px] py-1.5">
                  {["60%", "45%"].map((l) => (
                    <i key={l} className="block h-3 rounded-ligne bg-squelette" style={{ width: l }} />
                  ))}
                </div>
              ) : rows.length === 0 ? (
                <p className="m-0 py-1 text-sm text-texte-discret">Rien de prévu.</p>
              ) : (
                <ul className="m-0 flex list-none flex-col p-0">
                  {rows.map((l) => {
                    const clickable = l.e.openable || Boolean(l.e.website_url);
                    // A past event dims its dot only: DESIGN.md never dims text.
                    const past = l.days.every(([, to]) => to < today);
                    const pole = poleOf(l.e);
                    const hub = hubName(l.e.hub_id);
                    return (
                      // The whole line is the link's target (44 px on a phone).
                      <li key={l.key} className="relative flex min-h-11 items-start gap-3 py-2.5 text-sm leading-snug md:min-h-0 md:py-1.5">
                        <span className="w-[5.5rem] flex-none font-bold text-texte-discret tabular-nums md:w-32">{dateLabel(l.days, month)}</span>
                        <span className="flex min-w-0 flex-1 flex-wrap items-center gap-x-3 gap-y-0.5 [overflow-wrap:anywhere]">
                          {/* The strike sits on the parent: `no-underline` on the link would cancel it. */}
                          <span className={`min-w-0 font-bold ${l.e.cancelled ? "line-through" : ""}`}>
                            {l.e.cancelled && <span className="sr-only">Annulé : </span>}
                            <EventLink
                              e={l.e}
                              className={`no-underline ${l.e.cancelled ? "text-texte-discret" : "text-encre"} ${clickable ? "after:absolute after:-inset-x-2 after:inset-y-0 after:rounded-md hover:underline hover:after:bg-prune/5 focus-visible:outline-none focus-visible:after:outline-2 focus-visible:after:outline-prune" : ""}`}
                            >
                              {l.e.title}
                            </EventLink>
                          </span>
                          {l.e.cancelled && (
                            <span aria-hidden="true" className="rounded-full bg-tuile-rose px-2 py-px text-xs font-bold text-ton-erreur">
                              Annulé
                            </span>
                          )}
                          {hub && <span className="rounded-full bg-encre/7 px-2 py-px text-xs font-bold text-encre-douce">{hub}</span>}
                          {pole && (
                            <span className="flex basis-full items-center gap-1.5 text-xs text-encre-douce md:basis-auto">
                              <span aria-hidden="true" className={`h-2 w-2 flex-none rounded-full ${past ? "opacity-50" : ""}`} style={{ background: pole.color }} />
                              <span className="sr-only">Pôle </span>
                              {pole.label}
                            </span>
                          )}
                        </span>
                      </li>
                    );
                  })}
                </ul>
              )}
            </section>
          );
        })}
      </div>
    </div>
  );
}
