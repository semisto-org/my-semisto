import { ecartEnJours, FUSEAU, heure, jourDe } from "../../lib/dates";
import type { MailAddress } from "../../api/mail";

const day = (iso: string, options: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("fr-BE", { timeZone: FUSEAU, ...options }).format(new Date(iso));
const sameYear = (iso: string, now: Date) => jourDe(iso).slice(0, 4) === jourDe(now).slice(0, 4);

/** In a list: « 16:42 », « Hier », « 12 déc. », « 12/03/2024 ». */
export function shortDate(iso: string, now = new Date()): string {
  const gap = ecartEnJours(jourDe(iso), jourDe(now));
  if (gap === 0) return heure(iso);
  if (gap === -1) return "Hier";
  return sameYear(iso, now) ? day(iso, { day: "numeric", month: "short" }) : day(iso, { day: "2-digit", month: "2-digit", year: "numeric" });
}

/** Among the newsletters: « Aujourd'hui », « Hier », « 21 déc. », « 12/03/2024 ». */
export const listDay = (iso: string, now = new Date()) => (jourDe(iso) === jourDe(now) ? "Aujourd'hui" : shortDate(iso, now));

/** « 24 décembre », « 24 décembre 2025 ». */
export const longDay = (iso: string, now = new Date()) => day(iso, { day: "numeric", month: "long", ...(sameYear(iso, now) ? {} : { year: "numeric" }) });

/** « janvier », « janvier 2025 ». */
export const sinceMonth = (iso: string, now = new Date()) => day(iso, { month: "long", ...(sameYear(iso, now) ? {} : { year: "numeric" }) });

/** On an email: « aujourd'hui, 16:42 », « hier, 16:42 », « 12 décembre, 16:42 ». */
export function longDate(iso: string, now = new Date()): string {
  const gap = ecartEnJours(jourDe(iso), jourDe(now));
  const when = gap === 0 ? "aujourd'hui" : gap === -1 ? "hier" : day(iso, { day: "numeric", month: "long", ...(sameYear(iso, now) ? {} : { year: "numeric" }) });
  return `${when}, ${heure(iso)}`;
}

/** On a comment: « 16:42 » today, then « hier, 16:42 ». */
export const commentDate = (iso: string, now = new Date()) => longDate(iso, now).replace(/^aujourd'hui, /, "");

/** When an email leaves: « aujourd'hui à 18:00 », « demain à 08:00 », « lun. 4 janv. à 08:00 ». */
export function leavingTime(iso: string, now = new Date()): string {
  const date = jourDe(iso);
  const gap = ecartEnJours(date, jourDe(now));
  return `${gap === 0 ? "aujourd'hui" : gap === 1 ? "demain" : reminderDay(date)} à ${heure(iso)}`;
}

/** The same on a row, « 08:00 » today, then the day. */
export const shortLeaving = (iso: string, now = new Date()) => (jourDe(iso) === jourDe(now) ? heure(iso) : reminderDay(jourDe(iso)));

/** The day `count` days from now, « 2026-12-24 ». */
export function dayIn(count: number, now = new Date()): string {
  const [y = 0, m = 1, d = 1] = jourDe(now).split("-").map(Number);
  return new Date(Date.UTC(y, m - 1, d + count)).toISOString().slice(0, 10);
}

/** « lun. 4 janv. » */
export const reminderDay = (date: string) => new Intl.DateTimeFormat("fr-BE", { timeZone: "UTC", weekday: "short", day: "numeric", month: "short" }).format(new Date(`${date}T00:00:00Z`));

/** The days of a search: « Du 3 au 12 déc. », « Depuis le 19 déc. », « Jusqu'au 12 déc. ». */
export function daysLabel(since: string | undefined, through: string | undefined, now = new Date()): string | null {
  const said = (date: string, month = true) => new Intl.DateTimeFormat("fr-BE", { timeZone: "UTC", day: "numeric", ...(month ? { month: "short" } : {}), ...(date.slice(0, 4) === jourDe(now).slice(0, 4) || !month ? {} : { year: "numeric" }) }).format(new Date(`${date}T00:00:00Z`));
  if (since && through) return since === through ? `Le ${said(since)}` : `Du ${said(since, since.slice(0, 7) !== through.slice(0, 7))} au ${said(through)}`;
  return since ? `Depuis le ${said(since)}` : through ? `Jusqu'au ${said(through)}` : null;
}

export function fileSize(bytes: number | null): string {
  if (!bytes) return "";
  const units: [number, string][] = [[1e9, "Go"], [1e6, "Mo"], [1e3, "Ko"]];
  const [unit, label] = units.find(([u]) => bytes >= u) ?? [1, "octets"];
  const value = bytes / unit;
  return `${new Intl.NumberFormat("fr-BE", { maximumFractionDigits: unit === 1e6 && value < 10 ? 1 : 0 }).format(value)} ${label}`;
}

export const addressName = (a: MailAddress) => a.name || a.email || "Expéditeur inconnu";

/** « Hélène » for « Hélène Marchal »; « Commune de Valmont » is not a first name. */
export function calledName({ name, email }: MailAddress): string | null {
  const words = name?.trim().split(/\s+/) ?? [];
  return words.length === 2 ? words[0]! : name || email;
}

export const subjectOf = (subject: string | null) => subject || "Sans objet";

type Recipients = { to: MailAddress[]; cc: MailAddress[]; bcc: MailAddress[] };

/** Who it is for, in a list: « À Odile Garnier », or « Cci … » when everyone is hidden. */
export const sentTo = ({ to, bcc }: Pick<Recipients, "to" | "bcc">) => ({ label: to.length || !bcc.length ? "À" : "Cci", names: (to.length ? to : bcc).map(addressName).join(", ") });

/** Everyone: « À Odile Garnier, Marc · Cci Sophie ». Empty when there is nobody. */
export const everyone = ({ to, cc, bcc }: Recipients) =>
  [["À", [...to, ...cc]] as const, ["Cci", bcc] as const].flatMap(([label, people]) => (people.length ? `${label} ${people.map(addressName).join(", ")}` : [])).join(" · ");

/** « Fwd: La cour de l'école », whatever it was already called. */
export const forwardSubject = (subject: string | null) => `Fwd: ${(subject ?? "").replace(/^(\s*(re|fwd?|tr|rép)\s*:\s*)+/i, "")}`.trim();
