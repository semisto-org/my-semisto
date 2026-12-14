import type { Evenement } from "../../api/agenda";
import { FUSEAU, jourDe } from "../../lib/dates";

// Where each event of the week grid goes (#381): its day column, its top and height from its hours, and its share
// of the column when events overlap. Pure functions, read in Brussels time whatever the browser's time zone.

export const DEBUT_DEFAUT = 8;
export const FIN_DEFAUT = 19;
const MINUIT = 24 * 60;
// The shortest block drawn: half an hour, so that two blocks that touch (9:00-9:30 then 9:30-10:00) never overlap.
export const DUREE_MIN = 30;

const minutesFormat = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: FUSEAU });

// Minutes since midnight, in Brussels.
export function minutesDe(instant: string | Date): number {
  const parts = minutesFormat.formatToParts(new Date(instant));
  const h = Number(parts.find((p) => p.type === "hour")?.value ?? 0);
  const m = Number(parts.find((p) => p.type === "minute")?.value ?? 0);
  return h * 60 + m;
}

// The days an event covers (a three-day course falls on all three).
export function joursDe(e: Pick<Evenement, "starts_at" | "ends_at">): [string, string] {
  const du = jourDe(e.starts_at);
  const au = e.ends_at ? jourDe(e.ends_at) : du;
  return [du, au < du ? du : au];
}

// An all-day event, or one that runs over several days, goes in the row above the hours: drawn at its hours, it
// would fill every column it touches.
export function enTete(e: Pick<Evenement, "starts_at" | "ends_at" | "all_day">): boolean {
  if (e.all_day) return true;
  const [du, au] = joursDe(e);
  // Ending at midnight sharp still belongs to the day it started.
  if (au > du && e.ends_at && minutesDe(e.ends_at) === 0 && jourDe(new Date(new Date(e.ends_at).getTime() - 60_000)) === du) return false;
  return au > du;
}

export type Place<E> = { e: E; debut: number; fin: number; colonne: number; colonnes: number };

// The timed events of one day, side by side where they overlap: each group of events that overlap (directly or
// through a chain) shares the column width equally, each event in the first free sub-column.
export function placer<E extends Pick<Evenement, "starts_at" | "ends_at">>(evenements: E[]): Place<E>[] {
  const places: Place<E>[] = evenements
    .map((e) => {
      const debut = minutesDe(e.starts_at);
      const finBrute = e.ends_at ? (jourDe(e.ends_at) > jourDe(e.starts_at) ? MINUIT : minutesDe(e.ends_at)) : debut + 60;
      const fin = Math.min(MINUIT, Math.max(finBrute, debut + DUREE_MIN));
      return { e, debut, fin, colonne: 0, colonnes: 1 };
    })
    .sort((a, b) => a.debut - b.debut || b.fin - a.fin);
  let groupe: Place<E>[] = [];
  let finGroupe = -1;
  const fermer = () => {
    const n = Math.max(1, ...groupe.map((p) => p.colonne + 1));
    for (const p of groupe) p.colonnes = n;
  };
  for (const p of places) {
    if (groupe.length > 0 && p.debut >= finGroupe) {
      fermer();
      groupe = [];
      finGroupe = -1;
    }
    const prises = new Set(groupe.filter((q) => q.fin > p.debut).map((q) => q.colonne));
    let c = 0;
    while (prises.has(c)) c++;
    p.colonne = c;
    groupe.push(p);
    finGroupe = Math.max(finGroupe, p.fin);
  }
  if (groupe.length > 0) fermer();
  return places;
}

// The hours shown: 8 h to 19 h, widened so that no event is cut.
export function plageHoraire(places: { debut: number; fin: number }[]): [number, number] {
  const debut = Math.min(DEBUT_DEFAUT, ...places.map((p) => Math.floor(p.debut / 60)));
  const fin = Math.min(24, Math.max(FIN_DEFAUT, ...places.map((p) => Math.ceil(p.fin / 60))));
  return [debut, fin];
}
