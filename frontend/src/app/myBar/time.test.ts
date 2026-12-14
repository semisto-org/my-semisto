import { describe, expect, it } from "vitest";
import { dayHeading, dueLabel, inHowLong, isOngoing, isOver, nextEvent, startsSoon } from "./time";

const ev = (id: number, starts: string, ends: string | null, extra: Partial<{ all_day: boolean; cancelled: boolean; ended: boolean }> = {}) => ({
  id,
  starts_at: starts,
  ends_at: ends,
  all_day: false,
  cancelled: false,
  ...extra,
});

// 2026-12-01, 11:15 in Brussels (UTC+1).
const NOW = new Date("2026-12-01T10:15:00Z");
const TODAY = "2026-12-01";

describe("the clock of the My Bar", () => {
  it("an event is ongoing between its start and its end, over afterwards", () => {
    const e = ev(1, "2026-12-01T11:00:00+01:00", "2026-12-01T12:00:00+01:00");
    expect(isOngoing(e, NOW)).toBe(true);
    expect(isOver(e, NOW)).toBe(false);
    expect(isOver(e, new Date("2026-12-01T11:00:00Z"))).toBe(true);
  });

  it("an event without an end lasts an hour; one marked ended is over", () => {
    expect(isOngoing(ev(1, "2026-12-01T10:30:00+01:00", null), NOW)).toBe(true);
    expect(isOver(ev(1, "2026-12-01T10:00:00+01:00", null), NOW)).toBe(true);
    expect(isOver(ev(1, "2026-12-01T11:00:00+01:00", "2026-12-01T13:00:00+01:00", { ended: true }), NOW)).toBe(true);
  });

  it("the next event is today's first not over, never all-day, cancelled or tomorrow's", () => {
    const events = [
      ev(1, "2026-12-01T09:00:00+01:00", "2026-12-01T10:00:00+01:00"),
      ev(2, "2026-12-01T00:00:00+01:00", null, { all_day: true }),
      ev(3, "2026-12-01T13:00:00+01:00", null, { cancelled: true }),
      ev(4, "2026-12-01T14:00:00+01:00", "2026-12-01T15:00:00+01:00"),
      ev(5, "2026-12-02T09:00:00+01:00", null),
    ];
    expect(nextEvent(events, TODAY, NOW)?.id).toBe(4);
    expect(nextEvent(events.slice(4), TODAY, NOW)).toBeNull();
  });

  it("the dot lights within the hour before the start, and during the event", () => {
    expect(startsSoon(ev(1, "2026-12-01T12:00:00+01:00", null), NOW)).toBe(true);
    expect(startsSoon(ev(1, "2026-12-01T14:00:00+01:00", null), NOW)).toBe(false);
    expect(startsSoon(ev(1, "2026-12-01T11:00:00+01:00", null), NOW)).toBe(true);
  });

  it("says how long until it starts", () => {
    expect(inHowLong("2026-12-01T14:00:00+01:00", NOW)).toBe("Dans 2 h 45");
    expect(inHowLong("2026-12-01T11:35:00+01:00", NOW)).toBe("Dans 20 min");
    expect(inHowLong("2026-12-01T12:15:00+01:00", NOW)).toBe("Dans 1 h");
  });

  it("names the days as the mockup does", () => {
    expect(dayHeading("2026-12-01", TODAY)).toBe("Aujourd'hui, mardi 1er décembre");
    expect(dayHeading("2026-12-02", TODAY)).toBe("Demain, mercredi 2");
    expect(dayHeading("2026-12-03", TODAY)).toBe("Jeudi 3");
  });

  it("names a late task's delay", () => {
    expect(dueLabel("2026-11-30", TODAY)).toBe("En retard d'un jour");
    expect(dueLabel("2026-11-28", TODAY)).toBe("En retard de 3 jours");
    expect(dueLabel("2026-12-01", TODAY)).toBe("Aujourd'hui");
  });
});
