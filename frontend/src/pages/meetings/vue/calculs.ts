import type { AgendaPoint, MeetingPage } from "../../../api/meetings";

// Les calculs de la vue réunion (Michael, 2026-12-17), sans React : ce que
// l'ordre du jour affiche (numéros, heures prévues, budget de temps, fin
// prévue) se déduit des points et de l'horloge, jamais d'un état stocké.

const heureFmt = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "Europe/Brussels" });

export const heure = (d: Date | string) => heureFmt.format(typeof d === "string" ? new Date(d) : d);

// « 15 min », « 1 h », « 1 h 30 ».
export function duree(total: number): string {
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return `${total} min`;
  return m === 0 ? `${h} h` : `${h} h ${String(m).padStart(2, "0")}`;
}

export const prenom = (name: string) => name.trim().split(/\s+/)[0] ?? name;

// Terminé = point traité OU pause confirmée : les deux partent dans la zone
// repliée « Terminés ».
export const termine = (p: AgendaPoint) => p.state === "covered";

// Le numéro d'un point parmi les points (les pauses ne comptent pas).
export function numeros(agenda: AgendaPoint[]): Map<number, number> {
  const out = new Map<number, number>();
  let n = 0;
  for (const p of agenda) if (p.kind === "point") out.set(p.id, ++n);
  return out;
}

// Heure prévue de début de chaque ligne : début de la réunion + durées cumulées
// (comme `ScheduleEntry#agenda_start_times`). Sans durée, la suite n'a plus d'heure.
export function debuts(startsAt: string | null | undefined, agenda: AgendaPoint[]): Map<number, Date> {
  const out = new Map<number, Date>();
  if (!startsAt) return out;
  let curseur: Date | null = new Date(startsAt);
  for (const p of agenda) {
    if (!curseur || Number.isNaN(curseur.getTime())) break;
    out.set(p.id, curseur);
    curseur = p.duration_minutes != null ? new Date(curseur.getTime() + p.duration_minutes * 60_000) : null;
  }
  return out;
}

export function finDeLaReunion(m: Pick<MeetingPage, "starts_at" | "planned_minutes">): Date | null {
  if (!m.starts_at || !m.planned_minutes) return null;
  return new Date(new Date(m.starts_at).getTime() + m.planned_minutes * 60_000);
}

// La fin PRÉVUE, recalculée en direct : maintenant + ce qui reste du point en
// cours (zéro s'il déborde : on finira au plus tôt maintenant) + les durées de
// tout ce qui n'est pas terminé après lui. `decalage` compare à la fin de
// l'événement (en minutes, positif = en retard).
export function finPrevue(m: Pick<MeetingPage, "agenda" | "starts_at" | "planned_minutes">, now: number): { fin: Date; decalage: number | null } | null {
  const courant = m.agenda.find((p) => p.state === "current");
  if (!courant?.current_since) return null;
  let minutes = 0;
  if (courant.duration_minutes) {
    const ecoule = (now - new Date(courant.current_since).getTime()) / 60_000;
    minutes += Math.max(0, courant.duration_minutes - ecoule);
  }
  const apres = m.agenda.slice(m.agenda.indexOf(courant) + 1);
  for (const p of apres) if (!termine(p)) minutes += p.duration_minutes ?? 0;
  const fin = new Date(now + Math.round(minutes) * 60_000);
  const prevue = finDeLaReunion(m);
  return { fin, decalage: prevue ? Math.round((fin.getTime() - prevue.getTime()) / 60_000) : null };
}

// Le budget de temps : un segment par ligne, au prorata de sa durée.
export type Segment = { id: number; poids: number; ton: "fait" | "courant" | "pause" | "avenir" };
export function budget(agenda: AgendaPoint[]): Segment[] {
  return agenda
    .filter((p) => (p.duration_minutes ?? 0) > 0)
    .map((p) => ({
      id: p.id,
      poids: p.duration_minutes ?? 0,
      ton: termine(p) ? "fait" : p.state === "current" ? "courant" : p.kind === "pause" ? "pause" : "avenir",
    }));
}

// « Terminés · 2 points, 1 pause ».
export function libelleTermines(points: number, pauses: number): string {
  const parts = [points ? `${points} ${points > 1 ? "points" : "point"}` : "", pauses ? `${pauses} ${pauses > 1 ? "pauses" : "pause"}` : ""].filter(Boolean);
  return `Terminés · ${parts.join(", ")}`;
}

// Déplacer une ligne : de `de` à `vers` (index dans l'ordre complet), le reste suit.
export function deplacer<T>(liste: T[], de: number, vers: number): T[] {
  const copie = liste.slice();
  const [x] = copie.splice(de, 1);
  if (x === undefined) return liste;
  copie.splice(vers, 0, x);
  return copie;
}

// Les heures VIVANTES de l'ordre du jour pendant la réunion : le point en cours
// à l'heure où il a vraiment commencé, ce qui suit à partir de sa fin prévue
// (ou de maintenant s'il déborde), en cumulant les durées. Ce qui précède garde
// son heure prévue. Ainsi la liste et la « Fin prévue » disent la même chose.
export function debutsVivants(startsAt: string | null | undefined, agenda: AgendaPoint[], now: number): Map<number, Date> {
  const out = debuts(startsAt, agenda);
  const i = agenda.findIndex((p) => p.state === "current");
  const courant = agenda[i];
  if (!courant?.current_since) return out;
  const depuis = new Date(courant.current_since);
  out.set(courant.id, depuis);
  let curseur: number | null = courant.duration_minutes != null ? Math.max(now, depuis.getTime() + courant.duration_minutes * 60_000) : null;
  for (const p of agenda.slice(i + 1)) {
    if (termine(p)) continue;
    if (curseur == null) {
      out.delete(p.id);
      continue;
    }
    out.set(p.id, new Date(curseur));
    curseur = p.duration_minutes != null ? curseur + p.duration_minutes * 60_000 : null;
  }
  return out;
}
