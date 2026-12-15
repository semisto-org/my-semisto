import { describe, expect, it } from "vitest";
import { champDateHeure, dateLongue, echeance, heure, ilYa, jourCourt, semos } from "./dates";

describe("dates de l'accueil", () => {
  it("écrit la date du jour en français, jour de la semaine en minuscules", () => {
    expect(dateLongue("2026-11-30")).toBe("lundi 30 novembre");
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
    // 23 h plus tôt, mais la veille à Bruxelles : « hier », pas « il y a 23 h ».
    expect(ilYa("2026-11-29T13:00:00Z", maintenant)).toBe("hier");
  });

  it("lit le jour et l'heure d'un événement à Bruxelles, quel que soit le navigateur", () => {
    expect(jourCourt("2026-11-30T23:30:00Z", "2026-12-01")).toBe("Auj.");
    expect(heure("2026-11-30T23:30:00Z")).toBe("00:30");
  });

  it("affiche les Semos comme la v1", () => {
    expect(semos(2700)).toBe("27");
    expect(semos(50)).toBe("0,5");
    expect(semos(-500)).toBe("−5");
  });

  it("le champ de programmation se lit dans le fuseau du hub, Bruxelles par défaut", () => {
    expect(champDateHeure("2026-12-10T08:00:00Z")).toBe("2026-12-10T09:00");
    expect(champDateHeure("2026-12-10T08:00:00Z", "America/Montreal")).toBe("2026-12-10T03:00");
  });
});
