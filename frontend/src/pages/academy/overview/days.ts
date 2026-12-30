import { heure, jourDe, plageCourte } from "../../../lib/dates";

// « 13 mars »; the year only when the day is about a year away or more.
export function longDay(iso: string, today: string = jourDe(new Date())): string {
  const far = Math.abs(Date.parse(iso.slice(0, 10)) - Date.parse(today)) > 330 * 24 * 60 * 60 * 1000;
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: far ? "numeric" : undefined, timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T00:00:00Z`));
}

// « 9h », « 9h30 ».
const clock = (iso: string) => heure(iso).replace(/^0/, "").replace(/[:h]00$/, "h").replace(":", "h");

// When a séance takes place, besides its date tile: its hours, or its range of days.
export function seanceTime(s: { debut: string; fin: string | null; journee: boolean }): string | null {
  const from = jourDe(s.debut);
  const to = s.fin ? jourDe(s.fin) : from;
  if (to > from) return plageCourte(from, to);
  if (s.journee) return "Toute la journée";
  return s.fin ? `${clock(s.debut)} à ${clock(s.fin)}` : clock(s.debut);
}
