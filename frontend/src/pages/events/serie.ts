import type { DateTime, EventFields, Scope } from "../../api/events";

// « Et les suivants » and « Toute la série » write on the series RULE, not on
// the occurrence being edited (ScheduleEntryComposition#update_schedule_entry!
// applies starts_at and ends_at to the rule, then lays the future out again).
// Sending the occurrence's own dates moved the rule's start to that day, and
// the earlier dates of the series vanished. So, for those two scopes, the
// dates sent are the rule's own, with the person's change carried over: the
// days the occurrence moved by, the new time of day, the new duration. Left
// untouched, they are exactly the rule's dates and nothing moves.
//
// « Et les suivants » does not split a series (v1 neither): moving its days
// would shift the dates before this occurrence too. That case is refused, with
// the way out, instead of being written wrong.

const JOUR = 86_400_000;
const pad = (n: number) => String(n).padStart(2, "0");

function lire(iso: string): number | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(iso);
  if (!m) return null;
  const [, y, mo, d, hh, mm] = m.map(Number) as [number, number, number, number, number, number];
  return Date.UTC(y, mo - 1, d, hh, mm);
}

const deDateTime = (m: DateTime) => lire(`${m.date}T${m.time || "00:00"}`);

function ecrire(ms: number): string {
  const d = new Date(ms);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}T${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;
}

const jourDe = (ms: number) => Math.floor(ms / JOUR) * JOUR;

export const DEPLACER_LES_SUIVANTS =
  "« Cet événement et les suivants » garde les jours de la série : pour changer de jour, choisis « Cet événement » ou « Toute la série ».";

export function champsPourLaSerie(
  fields: EventFields,
  scope: Scope,
  occurrence: { starts: DateTime },
  serie: { starts: DateTime } | null,
): { fields: EventFields } | { erreur: string } {
  if (scope === "this" || !serie) return { fields };
  const nouveau = lire(fields.starts_at);
  const avant = deDateTime(occurrence.starts);
  const regle = deDateTime(serie.starts);
  if (nouveau === null || avant === null || regle === null) return { fields };

  const jours = (jourDe(nouveau) - jourDe(avant)) / JOUR;
  if (scope === "following" && jours !== 0) return { erreur: DEPLACER_LES_SUIVANTS };

  const debut = jourDe(regle) + jours * JOUR + (nouveau - jourDe(nouveau));
  const fin = lire(fields.ends_at);
  return {
    fields: { ...fields, starts_at: ecrire(debut), ends_at: fin === null ? fields.ends_at : ecrire(debut + (fin - nouveau)) },
  };
}
