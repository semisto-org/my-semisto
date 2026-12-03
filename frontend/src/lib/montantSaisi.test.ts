import { describe, expect, it } from "vitest";
import { lireMontant, lireMontantPositif, versSaisie, versSaisieCourte } from "./montantSaisi";
import partages from "./montantSaisi.cas.json";
import { centsSaisis } from "../api/administratifComptoir";

// Les cas partagés avec le serveur (test/models/montant_saisi_parite_test.rb) :
// ce que le front lit, le serveur le lit pareil, et l'inverse.
const cas = partages.cas as [string, number | null][];

describe("lireMontant : la lecture de MontantSaisi", () => {
  it.each(cas)("« %s » se lit %s", (texte, attendu) => {
    expect(lireMontant(texte)).toBe(attendu);
  });
});

describe("lireMontantPositif", () => {
  it("refuse zéro, un négatif et ce qui ne se lit pas", () => {
    expect(lireMontantPositif("29,50")).toBe(2950);
    expect(lireMontantPositif("1.234,50")).toBe(123_450);
    for (const refuse of ["0", "-3", "abc", "1.234", ""]) expect(lireMontantPositif(refuse)).toBeNull();
  });
});

describe("vers le champ de saisie", () => {
  it("versSaisie : deux décimales, sans signe, relu à l'identique", () => {
    expect(versSaisie(123_456)).toBe("1234,56");
    expect(versSaisie(1_200)).toBe("12,00");
    expect(versSaisie(-950)).toBe("9,50");
    for (const cents of [0, 5, 1_250, 123_456, 98_765_432]) expect(lireMontant(versSaisie(cents))).toBe(cents);
  });

  it("versSaisieCourte : sans décimales inutiles, vide pour un montant absent", () => {
    expect(versSaisieCourte(9_500)).toBe("95");
    expect(versSaisieCourte(8_050)).toBe("80,5");
    expect(versSaisieCourte(123_456)).toBe("1234,56");
    expect(versSaisieCourte(5)).toBe("0,05");
    expect(versSaisieCourte(-1_250)).toBe("-12,5");
    expect(versSaisieCourte(null)).toBe("");
    expect(versSaisieCourte(undefined)).toBe("");
    for (const cents of [0, 5, 8_050, 123_456, -1_250]) expect(lireMontant(versSaisieCourte(cents))).toBe(cents);
  });
});

describe("centsSaisis (Comptoir) : la même lecture, vide vaut zéro", () => {
  it.each(cas.filter(([texte]) => texte.replace(/[\s\u00a0\u202f€]/g, "")))("« %s »", (texte, attendu) => {
    expect(centsSaisis(texte)).toBe(attendu);
  });
  it("vide", () => {
    expect(centsSaisis("")).toBe(0);
    expect(centsSaisis("  ")).toBe(0);
  });
});
