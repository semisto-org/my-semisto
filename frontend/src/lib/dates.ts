import { amount } from "./semos";

// Dates de l'accueil, en français, relatives au jour affiché par le serveur.
const DAY = 24 * 60 * 60 * 1000;

// Le jour affiché vient du serveur (heure de Bruxelles) : les heures et les
// jours d'un événement se lisent dans le même fuseau, quel que soit celui du
// navigateur (un membre en voyage, une horloge décalée autour de minuit).
export const TIMEZONE = "Europe/Brussels";

// « 2026-11-30 » : le jour calendaire d'un instant, à Bruxelles.
export function dayOf(instant: string | Date): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: TIMEZONE, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date(instant));
}

// « 2026-12-08T09:30 » : un instant lu dans le fuseau du hub (Bruxelles par
// défaut), pour un champ datetime-local (la programmation d'un brouillon se
// saisit à l'heure du hub).
export function hourDateField(instant: string, timezone: string = TIMEZONE): string {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat("en-CA", { timeZone: timezone, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
      .formatToParts(new Date(instant))
      .map((p) => [p.type, p.value]),
  );
  return `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}`;
}

export function localDay(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1);
}

export function gapInDays(iso: string, today: string): number {
  return Math.round((localDay(iso).getTime() - localDay(today).getTime()) / DAY);
}

// « lundi 30 novembre », French keeps weekdays and months lowercase.
export function longDate(iso: string): string {
  return new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long" }).format(localDay(iso));
}

// « 15 décembre ».
export function dayAndMonth(iso: string): string {
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long" }).format(localDay(iso));
}

// L'échéance d'une tâche : « Aujourd'hui », « Hier », « Il y a 3 jours ».
export function dueDate(dueOn: string, today: string): string {
  const gap = gapInDays(dueOn, today);
  if (gap === 0) return "Aujourd'hui";
  if (gap === -1) return "Hier";
  if (gap < 0) return `Il y a ${-gap} jours`;
  if (gap === 1) return "Demain";
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short" }).format(localDay(dueOn));
}

// Le jour d'un événement dans la colonne de gauche : « Auj. », « Demain », « Mer. ».
export function shortDay(startsAt: string, today: string): string {
  const gap = gapInDays(dayOf(startsAt), today);
  if (gap === 0) return "Auj.";
  if (gap === 1) return "Demain";
  const day = new Intl.DateTimeFormat("fr-BE", { weekday: "short", timeZone: TIMEZONE }).format(new Date(startsAt));
  return day.charAt(0).toUpperCase() + day.slice(1);
}

export function hour(iso: string): string {
  return new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(new Date(iso));
}

// « il y a 2 h », « il y a 3 jours », « à l'instant »
export function itYa(iso: string, currentNow: Date = new Date()): string {
  const minutes = Math.max(0, Math.round((currentNow.getTime() - new Date(iso).getTime()) / 60000));
  if (minutes < 1) return "à l'instant";
  if (minutes < 60) return `il y a ${minutes} min`;
  const hours = Math.round(minutes / 60);
  const days = gapInDays(dayOf(currentNow), dayOf(iso));
  if (days === 0) return `il y a ${hours} h`;
  return days === 1 ? "hier" : `il y a ${days} jours`;
}

// Les Semos sont en centi-Semos, affichés comme la v1 (Semos.amount) : « 27 », « 0,5 ».
// Un seul formateur pour toute l'app : celui de « Mes Semos » (lib/semos.ts).
export function semos(cents: number): string {
  return amount(cents);
}

// ── Calendrier : des jours « AAAA-MM-JJ », calculés en UTC (aucun changement
// d'heure ne décale un jour).
function toUtc(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
}
const toIso = (d: Date) => d.toISOString().slice(0, 10);

export function addDays(iso: string, n: number): string {
  const d = toUtc(iso);
  d.setUTCDate(d.getUTCDate() + n);
  return toIso(d);
}

// Le lundi de la semaine d'un jour.
export function mondayOf(iso: string): string {
  const day = toUtc(iso).getUTCDay(); // 0 = dimanche
  return addDays(iso, -((day + 6) % 7));
}

export function monthFirst(iso: string): string {
  return `${iso.slice(0, 7)}-01`;
}

export function addMonth(iso: string, n: number): string {
  const d = toUtc(monthFirst(iso));
  d.setUTCMonth(d.getUTCMonth() + n);
  return toIso(d);
}

export function monthLast(iso: string): string {
  return addDays(addMonth(iso, 1), -1);
}

// Les jours de `du` à `au` compris.
export function daysBetween(from: string, to: string): string[] {
  const days: string[] = [];
  for (let j = from; j <= to; j = addDays(j, 1)) days.push(j);
  return days;
}

const fmt = (options: Intl.DateTimeFormatOptions, iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { ...options, timeZone: "UTC" }).format(toUtc(iso));

// « Décembre 2026 »
export function yearMonth(iso: string): string {
  const t = fmt({ month: "long", year: "numeric" }, iso);
  return t.charAt(0).toUpperCase() + t.slice(1);
}

// « 30 novembre – 6 décembre 2026 » sans tiret cadratin : « 30 nov. au 6 déc. 2026 ».
export function range(from: string, to: string): string {
  const sameMonth = from.slice(0, 7) === to.slice(0, 7);
  const start = sameMonth ? fmt({ day: "numeric" }, from) : fmt({ day: "numeric", month: "long" }, from);
  return `${start} au ${fmt({ day: "numeric", month: "long", year: "numeric" }, to)}`;
}

// « Lun. », « Mar. » pour l'en-tête de la grille.
export function shortWeekDay(iso: string): string {
  const t = fmt({ weekday: "short" }, iso);
  return t.charAt(0).toUpperCase() + t.slice(1);
}

export function dayNumber(iso: string): number {
  return toUtc(iso).getUTCDate();
}

// Les dates d'une session Academy, comme `academio_date_range` en v1, sans
// tiret : « 5 sept. 2026 », « 23 au 24 janv. 2027 », « 19 sept. au 12 juin 2027 »,
// « 19 sept. 2026 au 12 juin 2027 ». Jamais deux fois l'année quand une suffit.
export function shortRange(from: string | null, to: string | null): string | null {
  if (!from) return null;
  const full = (iso: string) => fmt({ day: "numeric", month: "short", year: "numeric" }, iso);
  if (!to || to === from) return full(from);
  if (from.slice(0, 4) !== to.slice(0, 4)) return `${full(from)} au ${full(to)}`;
  const start = from.slice(0, 7) === to.slice(0, 7) ? fmt({ day: "numeric" }, from) : fmt({ day: "numeric", month: "short" }, from);
  return `${start} au ${full(to)}`;
}

// « jeu. 5 déc. » : l'échéance d'une étape de workflow (v1 : `workflow_run`).
export function dueDateDay(iso: string): string {
  return fmt({ weekday: "short", day: "numeric", month: "short" }, iso);
}

// « janv. » : un mois de la frise.
export function shortMonth(iso: string): string {
  return fmt({ month: "short" }, iso);
}

// « 18 déc. » cette année, « 18 déc. 2025 » sinon : LE format d'une date dans
// une liste (audit design 2026-12-15, lot 5), jamais « 18/12/2026 ».
export function listDate(iso: string, today: string = dayOf(new Date())): string {
  const sameYear = iso.slice(0, 4) === today.slice(0, 4);
  return fmt(sameYear ? { day: "numeric", month: "short" } : { day: "numeric", month: "short", year: "numeric" }, iso.slice(0, 10));
}
