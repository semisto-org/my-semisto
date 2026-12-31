import type { Event } from "../../api/agenda";
import { TIMEZONE, dayOf } from "../../lib/dates";

// Where each event of the week grid goes (#381): its day column, its top and height from its hours, and its share
// of the column when events overlap. Pure functions, read in Brussels time whatever the browser's time zone.

export const DEFAULT_START = 8;
export const DEFAULT_END = 19;
const MIDNIGHT = 24 * 60;
// The shortest block drawn: half an hour, so that two blocks that touch (9:00-9:30 then 9:30-10:00) never overlap.
export const MIN_DURATION = 30;

const minutesFormat = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: TIMEZONE });

// Minutes since midnight, in Brussels.
export function minutesOf(instant: string | Date): number {
  const parts = minutesFormat.formatToParts(new Date(instant));
  const h = Number(parts.find((p) => p.type === "hour")?.value ?? 0);
  const m = Number(parts.find((p) => p.type === "minute")?.value ?? 0);
  return h * 60 + m;
}

// The days an event covers (a three-day course falls on all three).
export function daysOf(e: Pick<Event, "starts_at" | "ends_at">): [string, string] {
  const from = dayOf(e.starts_at);
  const to = e.ends_at ? dayOf(e.ends_at) : from;
  return [from, to < from ? from : to];
}

// An all-day event, or one that runs over several days, goes in the row above the hours: drawn at its hours, it
// would fill every column it touches.
export function header(e: Pick<Event, "starts_at" | "ends_at" | "all_day">): boolean {
  if (e.all_day) return true;
  const [from, to] = daysOf(e);
  // Ending at midnight sharp still belongs to the day it started.
  if (to > from && e.ends_at && minutesOf(e.ends_at) === 0 && dayOf(new Date(new Date(e.ends_at).getTime() - 60_000)) === from) return false;
  return to > from;
}

export type Place<E> = { e: E; start: number; finish: number; column: number; columns: number };

// The timed events of one day, side by side where they overlap: each group of events that overlap (directly or
// through a chain) shares the column width equally, each event in the first free sub-column.
export function placeEvent<E extends Pick<Event, "starts_at" | "ends_at">>(events: E[]): Place<E>[] {
  const seats: Place<E>[] = events
    .map((e) => {
      const start = minutesOf(e.starts_at);
      const rawEnd = e.ends_at ? (dayOf(e.ends_at) > dayOf(e.starts_at) ? MIDNIGHT : minutesOf(e.ends_at)) : start + 60;
      const end = Math.min(MIDNIGHT, Math.max(rawEnd, start + MIN_DURATION));
      return { e, start: start, finish: end, column: 0, columns: 1 };
    })
    .sort((a, b) => a.start - b.start || b.finish - a.finish);
  let group: Place<E>[] = [];
  let groupEnd = -1;
  const close = () => {
    const n = Math.max(1, ...group.map((p) => p.column + 1));
    for (const p of group) p.columns = n;
  };
  for (const p of seats) {
    if (group.length > 0 && p.start >= groupEnd) {
      close();
      group = [];
      groupEnd = -1;
    }
    const taken = new Set(group.filter((q) => q.finish > p.start).map((q) => q.column));
    let c = 0;
    while (taken.has(c)) c++;
    p.column = c;
    group.push(p);
    groupEnd = Math.max(groupEnd, p.finish);
  }
  if (group.length > 0) close();
  return seats;
}

// The hours shown: 8 h to 19 h, widened so that no event is cut.
export function scheduleRange(seats: { start: number; finish: number }[]): [number, number] {
  const start = Math.min(DEFAULT_START, ...seats.map((p) => Math.floor(p.start / 60)));
  const end = Math.min(24, Math.max(DEFAULT_END, ...seats.map((p) => Math.ceil(p.finish / 60))));
  return [start, end];
}
