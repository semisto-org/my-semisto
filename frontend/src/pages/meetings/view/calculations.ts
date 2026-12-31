import type { AgendaPoint, MeetingPage } from "../../../api/meetings";

// Les calculs de la vue réunion (Michael, 2026-12-17), sans React : ce que
// l'ordre du jour affiche (numéros, heures prévues, budget de temps, fin
// prévue) se déduit des points et de l'horloge, jamais d'un état stocké.

const fmtHour = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", hour12: false, timeZone: "Europe/Brussels" });

export const hour = (d: Date | string) => fmtHour.format(typeof d === "string" ? new Date(d) : d);

// « 15 min », « 1 h », « 1 h 30 ».
export function duration(total: number): string {
  const h = Math.floor(total / 60);
  const m = total % 60;
  if (h === 0) return `${total} min`;
  return m === 0 ? `${h} h` : `${h} h ${String(m).padStart(2, "0")}`;
}

export const firstName = (name: string) => name.trim().split(/\s+/)[0] ?? name;

// Terminé = point traité OU pause confirmée : les deux partent dans la zone
// repliée « Terminés ».
export const finished = (p: AgendaPoint) => p.state === "covered";

// Le numéro d'un point parmi les points (les pauses ne comptent pas).
export function numbers(agenda: AgendaPoint[]): Map<number, number> {
  const out = new Map<number, number>();
  let n = 0;
  for (const p of agenda) if (p.kind === "point") out.set(p.id, ++n);
  return out;
}

// Heure prévue de début de chaque ligne : début de la réunion + durées cumulées
// (comme `ScheduleEntry#agenda_start_times`). Sans durée, la suite n'a plus d'heure.
export function starts(startsAt: string | null | undefined, agenda: AgendaPoint[]): Map<number, Date> {
  const out = new Map<number, Date>();
  if (!startsAt) return out;
  let cursor: Date | null = new Date(startsAt);
  for (const p of agenda) {
    if (!cursor || Number.isNaN(cursor.getTime())) break;
    out.set(p.id, cursor);
    cursor = p.duration_minutes != null ? new Date(cursor.getTime() + p.duration_minutes * 60_000) : null;
  }
  return out;
}

export function meetingEnd(m: Pick<MeetingPage, "starts_at" | "planned_minutes">): Date | null {
  if (!m.starts_at || !m.planned_minutes) return null;
  return new Date(new Date(m.starts_at).getTime() + m.planned_minutes * 60_000);
}

// La fin PRÉVUE, recalculée en direct : maintenant + ce qui reste du point en
// cours (zéro s'il déborde : on finira au plus tôt maintenant) + les durées de
// tout ce qui n'est pas terminé après lui. `decalage` compare à la fin de
// l'événement (en minutes, positif = en retard).
export function plannedEnd(m: Pick<MeetingPage, "agenda" | "starts_at" | "planned_minutes">, now: number): { finish: Date; offset: number | null } | null {
  const current = m.agenda.find((p) => p.state === "current");
  if (!current?.current_since) return null;
  let minutes = 0;
  if (current.duration_minutes) {
    const elapsed = (now - new Date(current.current_since).getTime()) / 60_000;
    minutes += Math.max(0, current.duration_minutes - elapsed);
  }
  const after = m.agenda.slice(m.agenda.indexOf(current) + 1);
  for (const p of after) if (!finished(p)) minutes += p.duration_minutes ?? 0;
  const end = new Date(now + Math.round(minutes) * 60_000);
  const planned = meetingEnd(m);
  return { finish: end, offset: planned ? Math.round((end.getTime() - planned.getTime()) / 60_000) : null };
}

// Le budget de temps : un segment par ligne, au prorata de sa durée.
export type Segment = { id: number; weight: number; tone: "done" | "current" | "pause" | "upcoming" };
export function budget(agenda: AgendaPoint[]): Segment[] {
  return agenda
    .filter((p) => (p.duration_minutes ?? 0) > 0)
    .map((p) => ({
      id: p.id,
      weight: p.duration_minutes ?? 0,
      tone: finished(p) ? "done" : p.state === "current" ? "current" : p.kind === "pause" ? "pause" : "upcoming",
    }));
}

// Déplacer une ligne : de `de` à `vers` (index dans l'ordre complet), le reste suit.
export function move<T>(list: T[], de: number, to: number): T[] {
  const copy = list.slice();
  const [x] = copy.splice(de, 1);
  if (x === undefined) return list;
  copy.splice(to, 0, x);
  return copy;
}

// Les heures VIVANTES de l'ordre du jour pendant la réunion : le point en cours
// à l'heure où il a vraiment commencé, ce qui suit à partir de sa fin prévue
// (ou de maintenant s'il déborde), en cumulant les durées. Ce qui précède garde
// son heure prévue. Ainsi la liste et la « Fin prévue » disent la même chose.
export function liveStarts(startsAt: string | null | undefined, agenda: AgendaPoint[], now: number): Map<number, Date> {
  const out = starts(startsAt, agenda);
  const i = agenda.findIndex((p) => p.state === "current");
  const current = agenda[i];
  if (!current?.current_since) return out;
  const from = new Date(current.current_since);
  out.set(current.id, from);
  let cursor: number | null = current.duration_minutes != null ? Math.max(now, from.getTime() + current.duration_minutes * 60_000) : null;
  for (const p of agenda.slice(i + 1)) {
    if (finished(p)) continue;
    if (cursor == null) {
      out.delete(p.id);
      continue;
    }
    out.set(p.id, new Date(cursor));
    cursor = p.duration_minutes != null ? cursor + p.duration_minutes * 60_000 : null;
  }
  return out;
}
