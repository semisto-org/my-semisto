import { describe, expect, it } from "vitest";
import { dateLongue, echeance, ilYa, semos } from "./dates";

describe("dates de l'accueil", () => {
  it("écrit la date du jour en français, majuscule en tête", () => {
    expect(dateLongue("2026-11-30")).toBe("Lundi 30 novembre");
  });

  it("dit l'échéance relativement au jour", () => {
    expect(echeance("2026-11-30", "2026-11-30")).toBe("Aujourd'hui");
    expect(echeance("2026-11-29", "2026-11-30")).toBe("Hier");
    expect(echeance("2026-11-27", "2026-11-30")).toBe("Il y a 3 jours");
    expect(echeance("2026-12-01", "2026-11-30")).toBe("Demain");
  });

  it("dit depuis quand", () => {
    const maintenant = new Date("2026-11-30T12:00:00Z");
    expect(ilYa("2026-11-30T11:58:00Z", maintenant)).toBe("il y a 2 min");
    expect(ilYa("2026-11-30T09:00:00Z", maintenant)).toBe("il y a 3 h");
    expect(ilYa("2026-11-27T12:00:00Z", maintenant)).toBe("il y a 3 jours");
  });

  it("affiche les Semos comme la v1", () => {
    expect(semos(2700)).toBe("27");
    expect(semos(50)).toBe("0,5");
    expect(semos(-500)).toBe("−5");
  });
});
