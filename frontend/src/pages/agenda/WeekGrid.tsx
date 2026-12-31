import { useEffect, useState, type DragEvent, type MouseEvent, type PointerEvent, type ReactNode } from "react";
import type { Agenda, Event, DatedTask } from "../../api/agenda";
import { longDate, hour, dayOf, shortWeekDay, dayNumber, range } from "../../lib/dates";
import { openRecording } from "../../lib/v1";
import { DRAG_TITLE, useDragWeek } from "./weekDrag";
import { usePanelClick } from "./EventPanel";
import { AgendaEvent, type EventSize } from "../../ui/AgendaEvent";
import { poleFromKey } from "../../ui/PoleChip";
import { header, daysOf, minutesOf, placeEvent, scheduleRange } from "./placement";
import { emptyWeekMessage, emptyWeek } from "./empty";

// The week view of the Agenda as an hourly grid (#381, maquette « Agenda · vue Semaine »): seven columns, one line
// per hour from 8 h to 19 h (widened when an event falls outside), each event at its start and as tall as it lasts,
// events that overlap side by side. All-day and multi-day events, school holidays, birthdays and dated tasks sit in
// a row above the hours. Times are read in Brussels. The phone keeps the list by day (Agenda.tsx).

// One hour of the grid, in rem (48 px at the default size, as in the mockup).
const REM_HOUR = 3;
// From this height the event shows its faces (DESIGN.md: avatars from 68 px); under the compact one, one line.
const LARGE_REM = 4.25;
const COMPACT_REM = 2.25;

const columnsClass = "grid grid-cols-[3.25rem_repeat(7,minmax(0,1fr))]";

type Props = {
  days: string[];
  data: Agenda;
  events: Event[];
  tasks: DatedTask[];
  today: string;
  hubName: (id: number) => string | null;
  // Absent on the home week: no « + » there, the agenda keeps the composer.
  onAdd?: (day: string, origin: HTMLElement) => void;
};

// « 9:00 à 11:00 », or how the event looks on a day it does not start or end on.
export function daySchedule(e: Event, day: string): string {
  const [from, to] = daysOf(e);
  if (e.all_day || (day > from && day < to)) return "journée";
  if (day > from) return e.ends_at ? `jusqu'à ${hour(e.ends_at)}` : "suite";
  if (to > from) return `dès ${hour(e.starts_at)}`;
  return e.ends_at ? `${hour(e.starts_at)} à ${hour(e.ends_at)}` : hour(e.starts_at);
}

// A video link given as the place reads « visio », as in the mockup.
export function readableVenue(e: Event): string | null {
  if (!e.location) return null;
  return /^https?:\/\//i.test(e.location.trim()) ? "visio" : e.location;
}

// The accessible name of an event: title, day and hours first, then what the colour, the ring and the faces say.
export function accessibleName(e: Event, day: string, hubName: (id: number) => string | null, pole: string | undefined, currentNow: Date): string {
  const past = isPast(e, currentNow);
  return [
    e.cancelled ? `Annulé : ${e.title}` : e.title,
    longDate(day).toLowerCase(),
    daySchedule(e, day),
    readableVenue(e),
    e.project,
    e.archived ? "projet archivé" : null,
    e.organizers.length > 0 ? `organisé par ${e.organizers.join(", ")}` : null,
    e.participants > 0 ? (e.participants === 1 ? "1 participant" : `${e.participants} participants`) : null,
    hubName(e.hub_id),
    pole ? `pôle ${pole}` : null,
    e.in_progress_meeting && !e.cancelled ? "réunion en cours" : e.in_progress && !e.cancelled ? "en cours" : null,
    past && !e.cancelled ? "passé" : null,
    e.mine ? "tu y participes" : e.organizes ? "tu organises" : null,
    !e.openable && e.website_url ? "page de l'activité, nouvel onglet" : null,
    e.mail_url ? "ouvrir l'email" : null,
  ]
    .filter(Boolean)
    .join(", ");
}

function isPast(e: Event, currentNow: Date): boolean {
  const end = new Date(e.ends_at ?? e.starts_at).getTime();
  return end < currentNow.getTime() && !e.in_progress && !e.in_progress_meeting;
}

// Where a click on an event leads: its page, else the public page of the activity (a showcase Academy session).
function link(e: Event): { href?: string; target?: string } {
  if (e.openable) return { href: openRecording(e.id) };
  if (e.website_url) return { href: e.website_url, target: "_blank" };
  if (e.mail_url) return { href: e.mail_url };
  return {};
}

function useNow(): Date {
  const [currentNow, setNow] = useState(() => new Date());
  useEffect(() => {
    const t = window.setInterval(() => setNow(new Date()), 60_000);
    return () => window.clearInterval(t);
  }, []);
  return currentNow;
}

export function WeekGrid({ days: days, data, events: events, tasks: tasks, today: today, hubName, onAdd }: Props) {
  const currentNow = useNow();
  const click = usePanelClick();
  const monday = days[0]!;
  const sunday = days[days.length - 1]!;
  const poleLabel = (key: string) => data.poles.find((p) => p.key === key)?.label;

  const onTop = events.filter(header);
  const schedules = events.filter((e) => !header(e));
  const byDay = new Map(days.map((j) => [j, placeEvent(schedules.filter((e) => dayOf(e.starts_at) === j))]));
  const [hStart, endHour] = scheduleRange([...byDay.values()].flat());
  const hours = Array.from({ length: endHour - hStart }, (_, k) => hStart + k);
  const rem = (minutes: number) => ((minutes - hStart * 60) / 60) * REM_HOUR;
  const totaleHeight = (endHour - hStart) * REM_HOUR;

  const drag = useDragWeek(days, hStart, endHour);
  const movable = (e: Event) => e.can_write === true;
  const open = (e: Event) => (ev: MouseEvent<HTMLElement>) => {
    if (drag.forbidClick(ev)) return;
    click(e)?.(ev);
  };
  const source = drag.sourceId == null ? undefined : events.find((e) => e.id === drag.sourceId);
  const ghost = source && drag.preview ? { ...source, starts_at: drag.preview.cacheStarts, ends_at: drag.preview.cacheEnds, all_day: drag.preview.all_day } : null;

  const dayColumn = days.indexOf(dayOf(currentNow));
  const minuteCurrent = minutesOf(currentNow);
  const nowRow = dayColumn >= 0 && minuteCurrent >= hStart * 60 && minuteCurrent <= endHour * 60;

  // The row above the hours: one item per span, laid out by the grid. The DOM (and so the Tab order) follows the
  // columns, left to right; on one day, holidays first, then events, birthdays and tasks.
  const columnOf = (from: string, to: string) => {
    const a = days.indexOf(from < monday ? monday : from);
    const b = days.indexOf(to > sunday ? sunday : to);
    return `${a + 2} / ${b + 3}`;
  };
  const row: { key: string; column: string; content: ReactNode }[] = ([
    ...data.holidays
      .filter((c) => c.until >= monday && c.from <= sunday)
      .map((c) => ({
        key: `c${c.hub_id}-${c.from}`,
        column: columnOf(c.from, c.until),
        content: (
          <span className="block truncate rounded-icone bg-bande-conge px-2 py-0.5 text-pastille text-encre-douce" data-testid="grille-conge">
            {c.label ?? "Congé scolaire"}
            {hubName(c.hub_id) && ` (${hubName(c.hub_id)})`}
          </span>
        ),
      })),
    ...onTop.map((e) => {
      const [from, to] = daysOf(e);
      const day = from < monday ? monday : from;
      return {
        key: `e${e.id}`,
        column: columnOf(from, to),
        content: (
          <span
            className={`block h-7 ${drag.sourceId === e.id ? "grille-source" : ""}`}
            data-movable={movable(e) ? "true" : undefined}
            onPointerDown={movable(e) ? (ev: PointerEvent<HTMLElement>) => drag.start(ev, e) : undefined}
            onDragStart={movable(e) ? (ev: DragEvent) => ev.preventDefault() : undefined}
          >
            <AgendaEvent
              heading={e.title}
              hour={e.all_day ? undefined : daySchedule(e, day)}
              pole={poleFromKey(e.pole)}
              size="compact"
              ongoing={e.in_progress}
              inProgressMeeting={e.in_progress_meeting}
              past={isPast(e, currentNow)}
              cancelled={e.cancelled}
              archived={e.archived}
              label={accessibleName(e, day, hubName, poleLabel(e.pole), currentNow)}
              {...link(e)}
              onClick={open(e)}
              title={movable(e) ? DRAG_TITLE : undefined}
              draggable={movable(e) ? false : undefined}
              className={movable(e) ? "grille-deplacable" : ""}
            />
          </span>
        ),
      };
    }),
    ...data.birthdays
      .filter((a) => days.includes(a.date))
      .map((a) => ({
        key: `a${a.date}-${a.name}`,
        column: columnOf(a.date, a.date),
        content: <span className="block truncate px-1 text-pastille text-texte-discret">Anniversaire de {a.name}</span>,
      })),
    ...tasks.map((t) => ({
      key: `t${t.id}`,
      column: columnOf(t.due_on, t.due_on),
      content: (
        <a
          href={openRecording(t.id)}
          data-testid="agenda-tache"
          className="block truncate rounded-icone bg-tuile-pousse px-2 py-0.5 text-pastille font-bold text-ton-succes no-underline hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
        >
          <span aria-hidden="true">✓ </span>
          <span className="sr-only">Tâche : </span>
          {t.title}
          {hubName(t.hub_id) && <span className="sr-only">{`, ${hubName(t.hub_id)}`}</span>}
        </a>
      ),
    })),
  ] as { key: string; column: string; content: ReactNode }[])
    .map((r, order) => ({ ...r, order: order }))
    .sort((a, b) => parseInt(a.column, 10) - parseInt(b.column, 10) || a.order - b.order);

  const size = (height: number): EventSize => (height >= LARGE_REM ? "grand" : height < COMPACT_REM ? "compact" : "normal");

  return (
    <section aria-label={`Semaine du ${range(monday, sunday)}`} className="overflow-hidden rounded-carte bg-surface shadow-carte-douce" data-testid="agenda-grille-semaine">
      {emptyWeek(data, events, tasks) && <p className="m-0 bg-fond-vide px-6 py-4 text-texte-discret">{emptyWeekMessage(data)}</p>}
      <div className="overflow-x-auto">
        <div className="min-w-[45rem]">
          <div className={`${columnsClass} border-b border-encre/10 bg-fond-vide`}>
            <span aria-hidden="true" />
            {days.map((j) => {
              const isToday = j === today;
              return (
                <div
                  key={j}
                  ref={drag.register("entete", j)}
                  data-zone="entete"
                  data-day={j}
                  className={`relative flex items-center justify-between gap-1 px-2 py-2 ${isToday ? "bg-prune/7" : ""}`}
                >
                  {drag.targets.includes(j) && <span className="grille-colonne-cible pointer-events-none absolute inset-0" aria-hidden="true" data-testid="grille-cible" />}
                  <span className="text-courant font-bold text-encre-douce" aria-current={isToday ? "date" : undefined}>
                    <span className="sr-only">{longDate(j)}</span>
                    <span aria-hidden="true" className={isToday ? "rounded-icone bg-encre-douce px-2 py-0.5 text-surface" : ""}>
                      {shortWeekDay(j)} {dayNumber(j)}
                    </span>
                  </span>
                  {onAdd && (
                    <button
                      type="button"
                      onClick={(ev) => onAdd(j, ev.currentTarget)}
                      className="inline-flex size-7 flex-none items-center justify-center rounded-full text-secondaire font-bold text-prune hover:bg-surface focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-prune"
                    >
                      <span aria-hidden="true">+</span>
                      <span className="sr-only">Ajouter un événement le {longDate(j).toLowerCase()}</span>
                    </button>
                  )}
                </div>
              );
            })}
          </div>

          {row.length > 0 && (
            <div className="relative">
              <ul aria-label="Journées, congés et tâches" className={`${columnsClass} m-0 list-none gap-y-0.5 border-b border-encre/10 p-0 py-1 [grid-auto-flow:row_dense]`}>
                {row.map((r) => (
                  <li key={r.key} className="min-w-0 px-0.5" style={{ gridColumn: r.column }}>
                    {r.content}
                  </li>
                ))}
              </ul>
              {ghost && header(ghost) && (
                <div className={`${columnsClass} pointer-events-none absolute inset-0`} aria-hidden="true" data-testid="grille-apercu">
                  <span className="block h-7 px-0.5" style={{ gridColumn: columnOf(...daysOf(ghost)) }}>
                    <AgendaEvent
                      heading={ghost.title}
                      hour={ghost.all_day ? undefined : daySchedule(ghost, dayOf(ghost.starts_at))}
                      pole={poleFromKey(ghost.pole)}
                      size="compact"
                      ongoing={ghost.in_progress}
                      inProgressMeeting={ghost.in_progress_meeting}
                      past={isPast(ghost, currentNow)}
                      cancelled={ghost.cancelled}
                      archived={ghost.archived}
                      label=""
                      className="grille-apercu"
                    />
                  </span>
                </div>
              )}
            </div>
          )}

          <div className={`${columnsClass} relative`} style={{ height: `${totaleHeight}rem` }}>
            <div aria-hidden="true" className="relative">
              {hours.map((h) => (
                <span key={h} className="absolute left-0 w-full border-t border-encre/7 pl-1 text-pastille text-texte-discret" style={{ top: `${rem(h * 60)}rem` }}>
                  {h}h
                </span>
              ))}
            </div>
            {days.map((j, i) => {
              const seats = byDay.get(j)!;
              return (
                <div
                  key={j}
                  ref={drag.register("heures", j)}
                  data-zone="heures"
                  data-day={j}
                  className={`relative border-l border-encre/7 ${j === today ? "bg-prune/7" : ""}`}
                  style={{ gridColumn: i + 2 }}
                >
                  {drag.targets.includes(j) && <span className="grille-colonne-cible pointer-events-none absolute inset-0" aria-hidden="true" data-testid="grille-cible" />}
                  {hours.map((h) => (
                    <span key={h} aria-hidden="true" className="pointer-events-none absolute inset-x-0 border-t border-encre/7" style={{ top: `${rem(h * 60)}rem` }} />
                  ))}
                  <ul aria-label={longDate(j)} className="m-0 list-none p-0">
                    {seats.map((p) => {
                      const height = Math.max(rem(p.finish) - Math.max(0, rem(p.start)), (30 / 60) * REM_HOUR);
                      const top = Math.min(Math.max(0, rem(p.start)), totaleHeight - height);
                      const width = 100 / p.columns;
                      const e = p.e;
                      return (
                        <li
                          key={e.id}
                          className={`absolute z-[1] px-0.5 py-px ${drag.sourceId === e.id ? "grille-source" : ""}`}
                          style={{ top: `${top}rem`, height: `${height}rem`, left: `${width * p.column}%`, width: `${width}%` }}
                          data-testid="grille-evenement"
                          data-movable={movable(e) ? "true" : undefined}
                          onPointerDown={movable(e) ? (ev) => drag.start(ev, e) : undefined}
                          onDragStart={movable(e) ? (ev) => ev.preventDefault() : undefined}
                        >
                          <AgendaEvent
                            heading={e.title}
                            hour={e.ends_at && size(height) !== "compact" ? `${hour(e.starts_at)} à ${hour(e.ends_at)}` : hour(e.starts_at)}
                            location={readableVenue(e)}
                            pole={poleFromKey(e.pole)}
                            size={size(height)}
                            people={e.people ?? e.organizers}
                            total={e.people_count}
                            ongoing={e.in_progress}
                            inProgressMeeting={e.in_progress_meeting}
                            past={isPast(e, currentNow)}
                            cancelled={e.cancelled}
                            archived={e.archived}
                            label={accessibleName(e, j, hubName, poleLabel(e.pole), currentNow)}
                            {...link(e)}
                            onClick={open(e)}
                            title={movable(e) ? DRAG_TITLE : undefined}
                            draggable={movable(e) ? false : undefined}
                            className={movable(e) ? "grille-deplacable" : ""}
                          />
                        </li>
                      );
                    })}
                  </ul>
                </div>
              );
            })}
            {ghost && !header(ghost) && schedulePreview(ghost)}
            {nowRow && (
              <span
                aria-hidden="true"
                data-testid="grille-maintenant"
                className="pointer-events-none absolute z-[2] h-0.5 bg-point-miel ring-1 ring-encre"
                style={{ top: `${rem(minuteCurrent)}rem`, left: `calc(3.25rem + (100% - 3.25rem) / 7 * ${dayColumn})`, width: "calc((100% - 3.25rem) / 7)" }}
              />
            )}
          </div>
        </div>
      </div>
      <p role="status" className="sr-only">
        {drag.announcement}
      </p>
    </section>
  );

  function schedulePreview(e: Event) {
    const place = placeEvent([e])[0];
    if (!place) return null;
    const index = days.indexOf(dayOf(e.starts_at));
    if (index < 0) return null;
    const height = Math.max(rem(place.finish) - Math.max(0, rem(place.start)), (30 / 60) * REM_HOUR);
    const top = Math.min(Math.max(0, rem(place.start)), totaleHeight - height);
    const when = e.ends_at && size(height) !== "compact" ? `${hour(e.starts_at)} à ${hour(e.ends_at)}` : hour(e.starts_at);
    return (
      <div
        data-testid="grille-apercu"
        aria-hidden="true"
        className="pointer-events-none absolute z-[4] px-0.5 py-px"
        style={{ top: `${top}rem`, height: `${height}rem`, left: `calc(3.25rem + (100% - 3.25rem) / 7 * ${index})`, width: `calc((100% - 3.25rem) / 7)` }}
      >
        <AgendaEvent
          heading={e.title}
          hour={when}
          location={readableVenue(e)}
          pole={poleFromKey(e.pole)}
          size={size(height)}
          people={e.people ?? e.organizers}
          total={e.people_count}
          ongoing={e.in_progress}
          inProgressMeeting={e.in_progress_meeting}
          past={isPast(e, currentNow)}
          cancelled={e.cancelled}
          archived={e.archived}
          label=""
          className="grille-apercu"
        />
      </div>
    );
  }
}
