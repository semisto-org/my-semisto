import type { Evenement } from "../../api/agenda";
import { ajouterJours, ecartEnJours, echeance, FUSEAU } from "../../lib/dates";

// The clock rules of the My Bar, in one place: the bar, its pill and the
// Agenda panel read the same answers. The server says the same at request
// time (app/models/my_bar.rb); here they follow the minutes without a refetch.

// An event without an end lasts an hour (`ScheduleEntry#ongoing?`).
const DEFAULT_DURATION = 60 * 60_000;
// The collapsed bar lights its dot when the next event starts within the hour.
const SOON = 60 * 60_000;

type Timed = Pick<Evenement, "starts_at" | "ends_at" | "all_day" | "cancelled"> & { ended?: boolean };

export const eventEnd = (e: Timed) => (e.ends_at ? new Date(e.ends_at) : new Date(new Date(e.starts_at).getTime() + DEFAULT_DURATION));

// All-day and cancelled events are never « on », never « over »: they have no hour.
const timed = (e: Timed) => !e.all_day && !e.cancelled;

export function isOngoing(e: Timed, now: Date): boolean {
  return timed(e) && !e.ended && new Date(e.starts_at) <= now && now < eventEnd(e);
}

export function isOver(e: Timed, now: Date): boolean {
  return timed(e) && (!!e.ended || eventEnd(e) <= now);
}

// The server says which event comes next (`next_event` of GET /my/bar); the
// clock only says when it is over, until the next read brings the following one.
export function liveNext<E extends Pick<Evenement, "starts_at" | "ends_at">>(next: E | null | undefined, now: Date): E | null {
  if (!next) return null;
  return isOver({ ...next, all_day: false, cancelled: false }, now) ? null : next;
}

export function startsSoon(e: Pick<Evenement, "starts_at" | "ends_at">, now: Date): boolean {
  const t = { ...e, all_day: false, cancelled: false };
  return isOngoing(t, now) || (new Date(e.starts_at).getTime() - now.getTime() <= SOON && !isOver(t, now));
}

// « Dans 2 h 45 », « Dans 20 min », « Dans 1 h ».
export function inHowLong(startsAt: string, now: Date): string {
  const minutes = Math.max(1, Math.round((new Date(startsAt).getTime() - now.getTime()) / 60_000));
  if (minutes < 60) return `Dans ${minutes} min`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m === 0 ? `Dans ${h} h` : `Dans ${h} h ${String(m).padStart(2, "0")}`;
}

// « 14:00 » at Brussels time, as on the mockup.
export const clock = (iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: FUSEAU }).format(new Date(iso)).replace(/\s/g, "");

function parts(day: string) {
  const [y, m, d] = day.split("-").map(Number);
  const date = new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1, 12));
  const weekday = new Intl.DateTimeFormat("fr-BE", { weekday: "long", timeZone: "UTC" }).format(date);
  const month = new Intl.DateTimeFormat("fr-BE", { month: "long", timeZone: "UTC" }).format(date);
  return { weekday, month, n: d ?? 1 };
}

const capitalize = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

// « Aujourd'hui, mardi 1er décembre », « Demain, mercredi 2 », « Jeudi 3 ».
export function dayHeading(day: string, today: string): string {
  const { weekday, month, n } = parts(day);
  const number = n === 1 ? "1er" : String(n);
  if (day === today) return `Aujourd'hui, ${weekday} ${number} ${month}`;
  if (day === ajouterJours(today, 1)) return `Demain, ${weekday} ${number}`;
  return capitalize(`${weekday} ${number}`);
}

// « En retard d'un jour », « En retard de 3 jours », else the screen's wording (« Aujourd'hui », « Demain », « 7 déc. »).
export function dueLabel(dueOn: string, today: string): string {
  const gap = ecartEnJours(dueOn, today);
  if (gap === -1) return "En retard d'un jour";
  if (gap < 0) return `En retard de ${-gap} jours`;
  return echeance(dueOn, today);
}
