import { montant } from "./semos";

// Dates de l'accueil, en français, relatives au jour affiché par le serveur.
const JOUR = 24 * 60 * 60 * 1000;

// Le jour affiché vient du serveur (heure de Bruxelles) : les heures et les
// jours d'un événement se lisent dans le même fuseau, quel que soit celui du
// navigateur (un membre en voyage, une horloge décalée autour de minuit).
export const FUSEAU = "Europe/Brussels";

// « 2026-11-30 » : le jour calendaire d'un instant, à Bruxelles.
export function jourDe(instant: string | Date): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: FUSEAU, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date(instant));
}

// « 2026-12-08T09:30 » : un instant lu dans le fuseau du hub (Bruxelles par
// défaut), pour un champ datetime-local (la programmation d'un brouillon se
// saisit à l'heure du hub).
export function champDateHeure(instant: string, fuseau: string = FUSEAU): string {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat("en-CA", { timeZone: fuseau, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
      .formatToParts(new Date(instant))
      .map((p) => [p.type, p.value]),
  );
  return `${parts.year}-${parts.month}-${parts.day}T${parts.hour}:${parts.minute}`;
}

export function jourLocal(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1);
}

export function ecartEnJours(iso: string, aujourdhui: string): number {
  return Math.round((jourLocal(iso).getTime() - jourLocal(aujourdhui).getTime()) / JOUR);
}

// « lundi 30 novembre », French keeps weekdays and months lowercase.
export function dateLongue(iso: string): string {
  return new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long" }).format(jourLocal(iso));
}

// L'échéance d'une tâche : « Aujourd'hui », « Hier », « Il y a 3 jours ».
export function echeance(dueOn: string, aujourdhui: string): string {
  const ecart = ecartEnJours(dueOn, aujourdhui);
  if (ecart === 0) return "Aujourd'hui";
  if (ecart === -1) return "Hier";
  if (ecart < 0) return `Il y a ${-ecart} jours`;
  if (ecart === 1) return "Demain";
  return new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short" }).format(jourLocal(dueOn));
}

// Le jour d'un événement dans la colonne de gauche : « Auj. », « Demain », « Mer. ».
export function jourCourt(startsAt: string, aujourdhui: string): string {
  const ecart = ecartEnJours(jourDe(startsAt), aujourdhui);
  if (ecart === 0) return "Auj.";
  if (ecart === 1) return "Demain";
  const jour = new Intl.DateTimeFormat("fr-BE", { weekday: "short", timeZone: FUSEAU }).format(new Date(startsAt));
  return jour.charAt(0).toUpperCase() + jour.slice(1);
}

export function heure(iso: string): string {
  return new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(new Date(iso));
}

// « il y a 2 h », « il y a 3 jours », « à l'instant »
export function ilYa(iso: string, maintenant: Date = new Date()): string {
  const minutes = Math.max(0, Math.round((maintenant.getTime() - new Date(iso).getTime()) / 60000));
  if (minutes < 1) return "à l'instant";
  if (minutes < 60) return `il y a ${minutes} min`;
  const heures = Math.round(minutes / 60);
  const jours = ecartEnJours(jourDe(maintenant), jourDe(iso));
  if (jours === 0) return `il y a ${heures} h`;
  return jours === 1 ? "hier" : `il y a ${jours} jours`;
}

// Les Semos sont en centi-Semos, affichés comme la v1 (Semos.amount) : « 27 », « 0,5 ».
// Un seul formateur pour toute l'app : celui de « Mes Semos » (lib/semos.ts).
export function semos(cents: number): string {
  return montant(cents);
}

// ── Calendrier : des jours « AAAA-MM-JJ », calculés en UTC (aucun changement
// d'heure ne décale un jour).
function versUtc(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1));
}
const versIso = (d: Date) => d.toISOString().slice(0, 10);

export function ajouterJours(iso: string, n: number): string {
  const d = versUtc(iso);
  d.setUTCDate(d.getUTCDate() + n);
  return versIso(d);
}

// Le lundi de la semaine d'un jour.
export function lundiDe(iso: string): string {
  const jour = versUtc(iso).getUTCDay(); // 0 = dimanche
  return ajouterJours(iso, -((jour + 6) % 7));
}

export function premierDuMois(iso: string): string {
  return `${iso.slice(0, 7)}-01`;
}

export function ajouterMois(iso: string, n: number): string {
  const d = versUtc(premierDuMois(iso));
  d.setUTCMonth(d.getUTCMonth() + n);
  return versIso(d);
}

export function dernierDuMois(iso: string): string {
  return ajouterJours(ajouterMois(iso, 1), -1);
}

// Les jours de `du` à `au` compris.
export function joursEntre(du: string, au: string): string[] {
  const jours: string[] = [];
  for (let j = du; j <= au; j = ajouterJours(j, 1)) jours.push(j);
  return jours;
}

const fmt = (options: Intl.DateTimeFormatOptions, iso: string) =>
  new Intl.DateTimeFormat("fr-BE", { ...options, timeZone: "UTC" }).format(versUtc(iso));

// « Décembre 2026 »
export function moisAnnee(iso: string): string {
  const t = fmt({ month: "long", year: "numeric" }, iso);
  return t.charAt(0).toUpperCase() + t.slice(1);
}

// « 30 novembre – 6 décembre 2026 » sans tiret cadratin : « 30 nov. au 6 déc. 2026 ».
export function plage(du: string, au: string): string {
  const memeMois = du.slice(0, 7) === au.slice(0, 7);
  const debut = memeMois ? fmt({ day: "numeric" }, du) : fmt({ day: "numeric", month: "long" }, du);
  return `${debut} au ${fmt({ day: "numeric", month: "long", year: "numeric" }, au)}`;
}

// « Lun. », « Mar. » pour l'en-tête de la grille.
export function jourSemaineCourt(iso: string): string {
  const t = fmt({ weekday: "short" }, iso);
  return t.charAt(0).toUpperCase() + t.slice(1);
}

export function numeroDuJour(iso: string): number {
  return versUtc(iso).getUTCDate();
}

// Les dates d'une session Academy, comme `academio_date_range` en v1, sans
// tiret : « 5 sept. 2026 », « 23 au 24 janv. 2027 », « 19 sept. au 12 juin 2027 »,
// « 19 sept. 2026 au 12 juin 2027 ». Jamais deux fois l'année quand une suffit.
export function plageCourte(du: string | null, au: string | null): string | null {
  if (!du) return null;
  const complet = (iso: string) => fmt({ day: "numeric", month: "short", year: "numeric" }, iso);
  if (!au || au === du) return complet(du);
  if (du.slice(0, 4) !== au.slice(0, 4)) return `${complet(du)} au ${complet(au)}`;
  const debut = du.slice(0, 7) === au.slice(0, 7) ? fmt({ day: "numeric" }, du) : fmt({ day: "numeric", month: "short" }, du);
  return `${debut} au ${complet(au)}`;
}

// « jeu. 5 déc. » : l'échéance d'une étape de workflow (v1 : `workflow_run`).
export function jourEcheance(iso: string): string {
  return fmt({ weekday: "short", day: "numeric", month: "short" }, iso);
}

// « janv. » : un mois de la frise.
export function moisCourt(iso: string): string {
  return fmt({ month: "short" }, iso);
}

// « 18 déc. » cette année, « 18 déc. 2025 » sinon : LE format d'une date dans
// une liste (audit design 2026-12-15, lot 5), jamais « 18/12/2026 ».
export function dateListe(iso: string, aujourdhui: string = jourDe(new Date())): string {
  const memeAnnee = iso.slice(0, 4) === aujourdhui.slice(0, 4);
  return fmt(memeAnnee ? { day: "numeric", month: "short" } : { day: "numeric", month: "short", year: "numeric" }, iso.slice(0, 10));
}
