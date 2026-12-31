import type { Event, EventSchedules } from "../../api/agenda";
import { addDays, hourDateField, longDate, gapInDays, TIMEZONE, hour, dayOf } from "../../lib/dates";
import { daysOf, minutesOf } from "./placement";

// Where a dragged event lands on the week grid. Times are Brussels wall time, whatever the
// browser's zone is. A timed event snaps to 15 minutes and stays on one day (its duration
// is kept, so a late drop clamps the start instead of spilling into the next day and
// jumping into the all-day row). An all-day or multi-day event shifts by whole days.

export const NOT_MINUTES = 15;
const MIN_DAY = 24 * 60;

export type Transaction = EventSchedules & { unchanged: boolean };

export type Box = {
  zone: "heures" | "entete";
  day: string;
  left: number;
  right: number;
  top: number;
  bottom: number;
};

export type Aimed = {
  zone: "heures" | "bande" | "dehors";
  day: string | null;
  // Pointer minutes since midnight, before snap. Set only over the hour grid.
  minutes: number | null;
};

type Parts = { year: number; month: number; day: number; hour: number; minute: number; second: number };

function partsBruxelles(instant: Date): Parts {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: TIMEZONE,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
  }).formatToParts(instant);
  const n = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
  return { year: n("year"), month: n("month"), day: n("day"), hour: n("hour") % 24, minute: n("minute"), second: n("second") };
}

// Minutes the zone is ahead of UTC at this instant.
function minutesOffset(instant: Date): number {
  const p = partsBruxelles(instant);
  const asUtc = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
  return Math.round((asUtc - instant.getTime()) / 60_000);
}

// The UTC instant of a Brussels wall-clock time (`jour` is YYYY-MM-DD, `minutes` since midnight).
export function instantBruxelles(day: string, minutes: number): Date {
  const [y, m, d] = day.split("-").map(Number);
  const h = Math.floor(minutes / 60);
  const mi = minutes % 60;
  const suppose = Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1, h, mi, 0);
  const offset = minutesOffset(new Date(suppose));
  let utc = suppose - offset * 60_000;
  const corrected = minutesOffset(new Date(utc));
  if (corrected !== offset) utc = suppose - corrected * 60_000;
  return new Date(utc);
}

// ISO 8601 with the Brussels offset, so the calendar day is the first ten characters.
export function isoBruxelles(instant: Date): string {
  const p = partsBruxelles(instant);
  const offset = minutesOffset(instant);
  const sign = offset >= 0 ? "+" : "-";
  const abs = Math.abs(offset);
  const oh = String(Math.floor(abs / 60)).padStart(2, "0");
  const om = String(abs % 60).padStart(2, "0");
  const day = `${String(p.year).padStart(4, "0")}-${String(p.month).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
  return `${day}T${String(p.hour).padStart(2, "0")}:${String(p.minute).padStart(2, "0")}:00${sign}${oh}:${om}`;
}

export function minutesDuration(e: Pick<Event, "starts_at" | "ends_at">): number {
  if (!e.ends_at) return 60;
  const min = Math.round((new Date(e.ends_at).getTime() - new Date(e.starts_at).getTime()) / 60_000);
  return min > 0 ? min : 60;
}

// Keep the block on the day it starts: the start cannot push the end past midnight.
export function alignOnDay(minutes: number, duration: number): number {
  const fits = Math.min(Math.max(duration, 1), MIN_DAY);
  return Math.min(MIN_DAY - fits, Math.max(0, minutes));
}

export function attach(minutes: number, duration: number): number {
  const aligned = alignOnDay(minutes, duration);
  const rounding = Math.round(aligned / NOT_MINUTES) * NOT_MINUTES;
  return alignOnDay(rounding, duration);
}

function unchangedTransaction(e: Event): Transaction {
  return {
    id: e.id,
    hubId: e.hub_id,
    all_day: e.all_day,
    starts_at: hourDateField(e.starts_at),
    ends_at: e.ends_at ? hourDateField(e.ends_at) : "",
    cacheStarts: e.starts_at,
    cacheEnds: e.ends_at,
    unchanged: true,
  };
}

function schedule(e: Event, day: string, minutes: number, duration: number): Transaction {
  const start = instantBruxelles(day, minutes);
  const end = e.ends_at ? new Date(start.getTime() + duration * 60_000) : null;
  const cacheStarts = isoBruxelles(start);
  const cacheEnds = end ? isoBruxelles(end) : null;
  const unchanged = dayOf(e.starts_at) === dayOf(cacheStarts) && minutesOf(e.starts_at) === minutesOf(cacheStarts);
  return {
    id: e.id,
    hubId: e.hub_id,
    all_day: false,
    starts_at: hourDateField(cacheStarts),
    ends_at: cacheEnds ? hourDateField(cacheEnds) : "",
    cacheStarts,
    cacheEnds,
    unchanged,
  };
}

// `snap`: the hour grid rounds to 15 minutes. The day header keeps the clock time.
export function scheduleMove(e: Event, day: string, minutes: number, snap: boolean): Transaction {
  const duration = minutesDuration(e);
  const start = snap ? attach(minutes, duration) : alignOnDay(minutes, duration);
  return schedule(e, day, start, duration);
}

// Shift an all-day or multi-day event by whole days. The grabbed day, not always the first
// day of the span, is what lands on the target: a Friday-to-Sunday block grabbed on Sunday
// and dropped on Saturday moves back one day.
export function shiftDays(e: Event, delta: number): Transaction {
  if (delta === 0) return unchangedTransaction(e);
  if (e.all_day) {
    const [from, to] = daysOf(e);
    const span = gapInDays(to, from);
    const newOf = addDays(from, delta);
    const newTo = addDays(newOf, span);
    const start = instantBruxelles(newOf, 0);
    const end = e.ends_at ? instantBruxelles(newTo, 0) : null;
    return {
      id: e.id,
      hubId: e.hub_id,
      all_day: true,
      starts_at: `${newOf}T00:00`,
      ends_at: end ? `${newTo}T00:00` : "",
      cacheStarts: isoBruxelles(start),
      cacheEnds: end ? isoBruxelles(end) : null,
      unchanged: false,
    };
  }
  const dayStart = addDays(dayOf(e.starts_at), delta);
  const start = instantBruxelles(dayStart, minutesOf(e.starts_at));
  const end = e.ends_at ? instantBruxelles(addDays(dayOf(e.ends_at), delta), minutesOf(e.ends_at)) : null;
  const cacheStarts = isoBruxelles(start);
  const cacheEnds = end ? isoBruxelles(end) : null;
  return {
    id: e.id,
    hubId: e.hub_id,
    all_day: false,
    starts_at: hourDateField(cacheStarts),
    ends_at: cacheEnds ? hourDateField(cacheEnds) : "",
    cacheStarts,
    cacheEnds,
    unchanged: false,
  };
}

export function moveSentence(title: string, m: Transaction): string {
  if (m.all_day) {
    const from = longDate(dayOf(m.cacheStarts));
    const toDay = m.cacheEnds ? dayOf(m.cacheEnds) : dayOf(m.cacheStarts);
    const when = toDay === dayOf(m.cacheStarts) ? from : `${from} au ${longDate(toDay)}`;
    return `« ${title} » déplacé : ${when}, toute la journée.`;
  }
  const end = m.cacheEnds ? ` à ${hour(m.cacheEnds)}` : "";
  return `« ${title} » déplacé : ${longDate(dayOf(m.cacheStarts))}, ${hour(m.cacheStarts)}${end}.`;
}

// Days of the visible week the drop lights up. A timed block lights its column; an all-day
// or multi-day block lights every day of its span that falls in the week.
export function targetDays(m: Transaction, days: string[], header: boolean): string[] {
  if (!header) {
    const day = dayOf(m.cacheStarts);
    return days.includes(day) ? [day] : [];
  }
  const [from, to] = daysOf({ starts_at: m.cacheStarts, ends_at: m.cacheEnds });
  return days.filter((j) => j >= from && j <= to);
}

export function minutesIn(y: number, box: Box, hStart: number, endHour: number): number {
  const height = box.bottom - box.top;
  if (height <= 0) return hStart * 60;
  const total = (endHour - hStart) * 60;
  return hStart * 60 + ((y - box.top) / height) * total;
}

// Which column the pointer is over. The band above the hours (day header and all-day row)
// changes the day and keeps the clock time. Anywhere else outside a column is not a drop.
export function aim(x: number, y: number, boxes: Box[], hStart: number, endHour: number): Aimed {
  const outside: Aimed = { zone: "dehors", day: null, minutes: null };
  const hours = boxes.filter((b) => b.zone === "heures");
  const headers = boxes.filter((b) => b.zone === "entete");
  const hour = hours.find((b) => x >= b.left && x < b.right && y >= b.top && y < b.bottom);
  if (hour) return { zone: "heures", day: hour.day, minutes: minutesIn(y, hour, hStart, endHour) };
  const header = headers.find((b) => x >= b.left && x < b.right);
  if (!header) return outside;
  const topStrip = Math.min(...headers.map((b) => b.top));
  const topHours = hours.length > 0 ? Math.min(...hours.map((b) => b.top)) : Math.max(...headers.map((b) => b.bottom));
  if (y >= topStrip && y < topHours) return { zone: "bande", day: header.day, minutes: null };
  return outside;
}
