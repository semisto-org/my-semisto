import { describe, expect, it } from "vitest";
import { hourDateField, longDate, dueDate, hour, itYa, shortDay, semos } from "./dates";

describe("dates de l'accueil", () => {
  it("écrit la date du jour en français, jour de la semaine en minuscules", () => {
    expect(longDate("2026-11-30")).toBe("lundi 30 novembre");
  });

  it("dit l'échéance relativement au jour", () => {
    expect(dueDate("2026-11-30", "2026-11-30")).toBe("Aujourd'hui");
    expect(dueDate("2026-11-29", "2026-11-30")).toBe("Hier");
    expect(dueDate("2026-11-27", "2026-11-30")).toBe("Il y a 3 jours");
    expect(dueDate("2026-12-01", "2026-11-30")).toBe("Demain");
  });

  it("dit depuis quand", () => {
    const currentNow = new Date("2026-11-30T12:00:00Z");
    expect(itYa("2026-11-30T11:58:00Z", currentNow)).toBe("il y a 2 min");
    expect(itYa("2026-11-30T09:00:00Z", currentNow)).toBe("il y a 3 h");
    expect(itYa("2026-11-27T12:00:00Z", currentNow)).toBe("il y a 3 jours");
    // 23 h plus tôt, mais la veille à Bruxelles : « hier », pas « il y a 23 h ».
    expect(itYa("2026-11-29T13:00:00Z", currentNow)).toBe("hier");
  });

  it("lit le jour et l'heure d'un événement à Bruxelles, quel que soit le navigateur", () => {
    expect(shortDay("2026-11-30T23:30:00Z", "2026-12-01")).toBe("Auj.");
    expect(hour("2026-11-30T23:30:00Z")).toBe("00:30");
  });

  it("affiche les Semos comme la v1", () => {
    expect(semos(2700)).toBe("27");
    expect(semos(50)).toBe("0,5");
    expect(semos(-500)).toBe("−5");
  });

  it("le champ de programmation se lit dans le fuseau du hub, Bruxelles par défaut", () => {
    expect(hourDateField("2026-12-10T08:00:00Z")).toBe("2026-12-10T09:00");
    expect(hourDateField("2026-12-10T08:00:00Z", "America/Montreal")).toBe("2026-12-10T03:00");
  });
});
