import { afterEach, describe, expect, it } from "vitest";
import { decalageServeur, maintenant, noterHeureServeur, oublierHeureServeur } from "./horloge";

afterEach(() => oublierHeureServeur());

describe("horloge du serveur", () => {
  it("corrige un portable qui retarde de deux minutes", () => {
    const local = Date.now();
    const serveur = new Date(local + 120_000).toUTCString();
    noterHeureServeur(serveur, local - 100, local + 100);
    expect(Math.abs(decalageServeur() - 120_000)).toBeLessThan(1_500);
    expect(Math.abs(maintenant() - (Date.now() + 120_000))).toBeLessThan(1_500);
  });

  it("ignore l'écart que l'en-tête à la seconde ne distingue pas", () => {
    const local = Date.now();
    noterHeureServeur(new Date(local).toUTCString(), local, local + 50);
    expect(decalageServeur()).toBe(0);
  });

  it("ignore une réponse lente, un en-tête absent ou illisible", () => {
    const local = Date.now();
    noterHeureServeur(new Date(local + 600_000).toUTCString(), local - 10_000, local);
    noterHeureServeur(null, local, local);
    noterHeureServeur("pas une date", local, local);
    expect(decalageServeur()).toBe(0);
  });
});
