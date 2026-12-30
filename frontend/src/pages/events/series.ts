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

const DAY = 86_400_000;
const pad = (n: number) => String(n).padStart(2, "0");

function read(iso: string): number | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(iso);
  if (!m) return null;
  const [, y, mo, d, hh, mm] = m.map(Number) as [number, number, number, number, number, number];
  return Date.UTC(y, mo - 1, d, hh, mm);
}

const dateTime = (m: DateTime) => read(`${m.date}T${m.time || "00:00"}`);

function write(ms: number): string {
  const d = new Date(ms);
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}T${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`;
}

const dayOf = (ms: number) => Math.floor(ms / DAY) * DAY;

export const MOVE_NEXT =
  "« Cet événement et les suivants » garde les jours de la série : pour changer de jour, choisis « Cet événement » ou « Toute la série ».";

export function fieldsForSeries(
  fields: EventFields,
  scope: Scope,
  occurrence: { starts: DateTime },
  series: { starts: DateTime } | null,
): { fields: EventFields } | { erreur: string } {
  if (scope === "this" || !series) return { fields };
  const fresh = read(fields.starts_at);
  const before = dateTime(occurrence.starts);
  const rule = dateTime(series.starts);
  if (fresh === null || before === null || rule === null) return { fields };

  const days = (dayOf(fresh) - dayOf(before)) / DAY;
  if (scope === "following" && days !== 0) return { erreur: MOVE_NEXT };

  const start = dayOf(rule) + days * DAY + (fresh - dayOf(fresh));
  const end = read(fields.ends_at);
  return {
    fields: { ...fields, starts_at: write(start), ends_at: end === null ? fields.ends_at : write(start + (end - fresh)) },
  };
}
