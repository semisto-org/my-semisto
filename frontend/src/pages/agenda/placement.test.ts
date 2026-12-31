import { describe, expect, it } from "vitest";
import { header, minutesOf, placeEvent, scheduleRange } from "./placement";

// Instants written in UTC; Brussels is UTC+1 in winter, UTC+2 in summer.
const ev = (id: number, starts_at: string, ends_at: string | null, all_day = false) => ({ id, starts_at, ends_at, all_day });

describe("placement de la grille de la semaine", () => {
  it("lit les heures à Bruxelles, été comme hiver", () => {
    expect(minutesOf("2026-12-02T08:30:00Z")).toBe(9 * 60 + 30);
    expect(minutesOf("2026-07-02T08:30:00Z")).toBe(10 * 60 + 30);
  });

  it("un jour de changement d'heure, l'événement est placé à l'heure affichée à Bruxelles", () => {
    // Dimanche 29 mars 2026, 2 h devient 3 h : 00:30Z est 1:30 (heure d'hiver), 02:00Z est 4:00 (heure d'été).
    const [spring] = placeEvent([ev(1, "2026-03-29T00:30:00Z", "2026-03-29T02:00:00Z")]);
    expect(spring).toMatchObject({ start: 90, finish: 240 });
    // Dimanche 25 octobre 2026, 3 h redevient 2 h : 08:00Z est 9:00, une réunion de deux heures finit à 11:00.
    const [autumn] = placeEvent([ev(2, "2026-10-25T08:00:00Z", "2026-10-25T10:00:00Z")]);
    expect(autumn).toMatchObject({ start: 9 * 60, finish: 11 * 60 });
  });

  it("un seul événement prend toute la colonne", () => {
    const [p] = placeEvent([ev(1, "2026-12-02T08:00:00Z", "2026-12-02T10:00:00Z")]);
    expect(p).toMatchObject({ start: 9 * 60, finish: 11 * 60, column: 0, columns: 1 });
  });

  it("deux événements simultanés se partagent la largeur sans se recouvrir", () => {
    const seats = placeEvent([ev(1, "2026-12-02T08:00:00Z", "2026-12-02T10:00:00Z"), ev(2, "2026-12-02T09:00:00Z", "2026-12-02T11:00:00Z")]);
    expect(seats.map((p) => [p.e.id, p.column, p.columns])).toEqual([
      [1, 0, 2],
      [2, 1, 2],
    ]);
  });

  it("une chaîne de chevauchements reste un groupe, et une colonne libérée se réutilise", () => {
    const seats = placeEvent([
      ev(1, "2026-12-02T08:00:00Z", "2026-12-02T09:00:00Z"),
      ev(2, "2026-12-02T08:30:00Z", "2026-12-02T10:00:00Z"),
      ev(3, "2026-12-02T09:00:00Z", "2026-12-02T09:30:00Z"),
    ]);
    const by = Object.fromEntries(seats.map((p) => [p.e.id, p]));
    expect(by[1]).toMatchObject({ column: 0, columns: 2 });
    expect(by[2]).toMatchObject({ column: 1, columns: 2 });
    expect(by[3]).toMatchObject({ column: 0, columns: 2 });
  });

  it("deux événements qui se touchent ne se partagent pas la colonne", () => {
    const seats = placeEvent([ev(1, "2026-12-02T08:00:00Z", "2026-12-02T08:30:00Z"), ev(2, "2026-12-02T08:30:00Z", "2026-12-02T09:00:00Z")]);
    expect(seats.every((p) => p.columns === 1 && p.column === 0)).toBe(true);
  });

  it("un événement sans fin dure une heure, un très court une demi-heure", () => {
    expect(placeEvent([ev(1, "2026-12-02T08:00:00Z", null)])[0]).toMatchObject({ start: 540, finish: 600 });
    expect(placeEvent([ev(1, "2026-12-02T08:00:00Z", "2026-12-02T08:05:00Z")])[0]).toMatchObject({ start: 540, finish: 570 });
  });

  it("journée entière et événement sur deux jours vont en tête ; finir à minuit reste dans la journée", () => {
    expect(header(ev(1, "2026-12-02T00:00:00Z", "2026-12-02T00:00:00Z", true))).toBe(true);
    expect(header(ev(2, "2026-12-02T16:00:00Z", "2026-12-03T09:00:00Z"))).toBe(true);
    expect(header(ev(3, "2026-12-02T08:00:00Z", "2026-12-02T10:00:00Z"))).toBe(false);
    // 21:00 to midnight, Brussels time.
    expect(header(ev(4, "2026-12-02T20:00:00Z", "2026-12-02T23:00:00Z"))).toBe(false);
    expect(placeEvent([ev(4, "2026-12-02T20:00:00Z", "2026-12-02T23:00:00Z")])[0]).toMatchObject({ start: 21 * 60, finish: 24 * 60 });
  });

  it("la plage est 8 h à 19 h, élargie pour ne rien couper", () => {
    expect(scheduleRange([])).toEqual([8, 19]);
    expect(scheduleRange([{ start: 7 * 60 + 30, finish: 9 * 60 }, { start: 20 * 60, finish: 21 * 60 + 15 }])).toEqual([7, 22]);
  });
});
