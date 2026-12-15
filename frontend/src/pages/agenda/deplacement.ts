import type { Evenement, HorairesEvenement } from "../../api/agenda";
import { ajouterJours, champDateHeure, dateLongue, ecartEnJours, FUSEAU, heure, jourDe } from "../../lib/dates";
import { joursDe, minutesDe } from "./placement";

// Where a dragged event lands on the week grid. Times are Brussels wall time, whatever the
// browser's zone is. A timed event snaps to 15 minutes and stays on one day (its duration
// is kept, so a late drop clamps the start instead of spilling into the next day and
// jumping into the all-day row). An all-day or multi-day event shifts by whole days.

export const PAS_MINUTES = 15;
const JOUR_MIN = 24 * 60;

export type Mouvement = HorairesEvenement & { inchange: boolean };

export type Boite = {
  zone: "heures" | "entete";
  jour: string;
  left: number;
  right: number;
  top: number;
  bottom: number;
};

export type Visee = {
  zone: "heures" | "bande" | "dehors";
  jour: string | null;
  // Pointer minutes since midnight, before snap. Set only over the hour grid.
  minutes: number | null;
};

type Parts = { year: number; month: number; day: number; hour: number; minute: number; second: number };

function partsBruxelles(instant: Date): Parts {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: FUSEAU,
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
function decalageMinutes(instant: Date): number {
  const p = partsBruxelles(instant);
  const commeUtc = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second);
  return Math.round((commeUtc - instant.getTime()) / 60_000);
}

// The UTC instant of a Brussels wall-clock time (`jour` is YYYY-MM-DD, `minutes` since midnight).
export function instantBruxelles(jour: string, minutes: number): Date {
  const [y, m, d] = jour.split("-").map(Number);
  const h = Math.floor(minutes / 60);
  const mi = minutes % 60;
  const suppose = Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1, h, mi, 0);
  const decalage = decalageMinutes(new Date(suppose));
  let utc = suppose - decalage * 60_000;
  const corrige = decalageMinutes(new Date(utc));
  if (corrige !== decalage) utc = suppose - corrige * 60_000;
  return new Date(utc);
}

// ISO 8601 with the Brussels offset, so the calendar day is the first ten characters.
export function isoBruxelles(instant: Date): string {
  const p = partsBruxelles(instant);
  const decalage = decalageMinutes(instant);
  const signe = decalage >= 0 ? "+" : "-";
  const abs = Math.abs(decalage);
  const oh = String(Math.floor(abs / 60)).padStart(2, "0");
  const om = String(abs % 60).padStart(2, "0");
  const jour = `${String(p.year).padStart(4, "0")}-${String(p.month).padStart(2, "0")}-${String(p.day).padStart(2, "0")}`;
  return `${jour}T${String(p.hour).padStart(2, "0")}:${String(p.minute).padStart(2, "0")}:00${signe}${oh}:${om}`;
}

export function dureeMinutes(e: Pick<Evenement, "starts_at" | "ends_at">): number {
  if (!e.ends_at) return 60;
  const min = Math.round((new Date(e.ends_at).getTime() - new Date(e.starts_at).getTime()) / 60_000);
  return min > 0 ? min : 60;
}

// Keep the block on the day it starts: the start cannot push the end past midnight.
export function calerSurLaJournee(minutes: number, duree: number): number {
  const tient = Math.min(Math.max(duree, 1), JOUR_MIN);
  return Math.min(JOUR_MIN - tient, Math.max(0, minutes));
}

export function accrocher(minutes: number, duree: number): number {
  const cale = calerSurLaJournee(minutes, duree);
  const arrondi = Math.round(cale / PAS_MINUTES) * PAS_MINUTES;
  return calerSurLaJournee(arrondi, duree);
}

function mouvementInchange(e: Evenement): Mouvement {
  return {
    id: e.id,
    hubId: e.hub_id,
    all_day: e.all_day,
    starts_at: champDateHeure(e.starts_at),
    ends_at: e.ends_at ? champDateHeure(e.ends_at) : "",
    cacheStarts: e.starts_at,
    cacheEnds: e.ends_at,
    inchange: true,
  };
}

function horaire(e: Evenement, jour: string, minutes: number, duree: number): Mouvement {
  const debut = instantBruxelles(jour, minutes);
  const fin = e.ends_at ? new Date(debut.getTime() + duree * 60_000) : null;
  const cacheStarts = isoBruxelles(debut);
  const cacheEnds = fin ? isoBruxelles(fin) : null;
  const inchange = jourDe(e.starts_at) === jourDe(cacheStarts) && minutesDe(e.starts_at) === minutesDe(cacheStarts);
  return {
    id: e.id,
    hubId: e.hub_id,
    all_day: false,
    starts_at: champDateHeure(cacheStarts),
    ends_at: cacheEnds ? champDateHeure(cacheEnds) : "",
    cacheStarts,
    cacheEnds,
    inchange,
  };
}

// `snap`: the hour grid rounds to 15 minutes. The day header keeps the clock time.
export function deplacementHoraire(e: Evenement, jour: string, minutes: number, snap: boolean): Mouvement {
  const duree = dureeMinutes(e);
  const debut = snap ? accrocher(minutes, duree) : calerSurLaJournee(minutes, duree);
  return horaire(e, jour, debut, duree);
}

// Shift an all-day or multi-day event by whole days. The grabbed day, not always the first
// day of the span, is what lands on the target: a Friday-to-Sunday block grabbed on Sunday
// and dropped on Saturday moves back one day.
export function decalerJours(e: Evenement, delta: number): Mouvement {
  if (delta === 0) return mouvementInchange(e);
  if (e.all_day) {
    const [du, au] = joursDe(e);
    const span = ecartEnJours(au, du);
    const nouveauDu = ajouterJours(du, delta);
    const nouveauAu = ajouterJours(nouveauDu, span);
    const debut = instantBruxelles(nouveauDu, 0);
    const fin = e.ends_at ? instantBruxelles(nouveauAu, 0) : null;
    return {
      id: e.id,
      hubId: e.hub_id,
      all_day: true,
      starts_at: `${nouveauDu}T00:00`,
      ends_at: fin ? `${nouveauAu}T00:00` : "",
      cacheStarts: isoBruxelles(debut),
      cacheEnds: fin ? isoBruxelles(fin) : null,
      inchange: false,
    };
  }
  const debutJour = ajouterJours(jourDe(e.starts_at), delta);
  const debut = instantBruxelles(debutJour, minutesDe(e.starts_at));
  const fin = e.ends_at ? instantBruxelles(ajouterJours(jourDe(e.ends_at), delta), minutesDe(e.ends_at)) : null;
  const cacheStarts = isoBruxelles(debut);
  const cacheEnds = fin ? isoBruxelles(fin) : null;
  return {
    id: e.id,
    hubId: e.hub_id,
    all_day: false,
    starts_at: champDateHeure(cacheStarts),
    ends_at: cacheEnds ? champDateHeure(cacheEnds) : "",
    cacheStarts,
    cacheEnds,
    inchange: false,
  };
}

export function phraseDeplacement(titre: string, m: Mouvement): string {
  if (m.all_day) {
    const du = dateLongue(jourDe(m.cacheStarts));
    const auJour = m.cacheEnds ? jourDe(m.cacheEnds) : jourDe(m.cacheStarts);
    const quand = auJour === jourDe(m.cacheStarts) ? du : `${du} au ${dateLongue(auJour)}`;
    return `« ${titre} » déplacé : ${quand}, toute la journée.`;
  }
  const fin = m.cacheEnds ? ` à ${heure(m.cacheEnds)}` : "";
  return `« ${titre} » déplacé : ${dateLongue(jourDe(m.cacheStarts))}, ${heure(m.cacheStarts)}${fin}.`;
}

// Days of the visible week the drop lights up. A timed block lights its column; an all-day
// or multi-day block lights every day of its span that falls in the week.
export function joursCibles(m: Mouvement, jours: string[], entete: boolean): string[] {
  if (!entete) {
    const jour = jourDe(m.cacheStarts);
    return jours.includes(jour) ? [jour] : [];
  }
  const [du, au] = joursDe({ starts_at: m.cacheStarts, ends_at: m.cacheEnds });
  return jours.filter((j) => j >= du && j <= au);
}

export function minutesDans(y: number, boite: Boite, debutH: number, finH: number): number {
  const hauteur = boite.bottom - boite.top;
  if (hauteur <= 0) return debutH * 60;
  const total = (finH - debutH) * 60;
  return debutH * 60 + ((y - boite.top) / hauteur) * total;
}

// Which column the pointer is over. The band above the hours (day header and all-day row)
// changes the day and keeps the clock time. Anywhere else outside a column is not a drop.
export function viser(x: number, y: number, boites: Boite[], debutH: number, finH: number): Visee {
  const dehors: Visee = { zone: "dehors", jour: null, minutes: null };
  const heures = boites.filter((b) => b.zone === "heures");
  const entetes = boites.filter((b) => b.zone === "entete");
  const heure = heures.find((b) => x >= b.left && x < b.right && y >= b.top && y < b.bottom);
  if (heure) return { zone: "heures", jour: heure.jour, minutes: minutesDans(y, heure, debutH, finH) };
  const entete = entetes.find((b) => x >= b.left && x < b.right);
  if (!entete) return dehors;
  const topBande = Math.min(...entetes.map((b) => b.top));
  const topHeures = heures.length > 0 ? Math.min(...heures.map((b) => b.top)) : Math.max(...entetes.map((b) => b.bottom));
  if (y >= topBande && y < topHeures) return { zone: "bande", jour: entete.jour, minutes: null };
  return dehors;
}
