import { hour, dayOf, shortRange } from "../../../lib/dates";

// « 13 mars »; the year only when the day is about a year away or more.
export function longDay(iso: string, today: string = dayOf(new Date())): string {
  const far = Math.abs(Date.parse(iso.slice(0, 10)) - Date.parse(today)) > 330 * 24 * 60 * 60 * 1000;
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: far ? "numeric" : undefined, timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));
}

// « 9h », « 9h30 ».
const clock = (iso: string) => hour(iso).replace(/^0/, "").replace(/[:h]00$/, "h").replace(":", "h");

// When a séance takes place, besides its date tile: its hours, or its range of days.
export function classSessionTime(s: { start: string; finish: string | null; all_day: boolean }): string | null {
  const from = dayOf(s.start);
  const to = s.finish ? dayOf(s.finish) : from;
  if (to > from) return shortRange(from, to);
  if (s.all_day) return "Toute la journée";
  return s.finish ? `${clock(s.start)} à ${clock(s.finish)}` : clock(s.start);
}
