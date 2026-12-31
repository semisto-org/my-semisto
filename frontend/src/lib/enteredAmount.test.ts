import { describe, expect, it } from "vitest";
import { readAmount, readPositifAmount, toInput, toShortInput } from "./enteredAmount";
import shares from "./enteredAmount.cas.json";
import { centsEntered } from "../api/administrationCounterSales";

// Les cas partagés avec le serveur (test/models/entered_amount_parity_test.rb) :
// ce que le front lit, le serveur le lit pareil, et l'inverse.
const item = shares.cas as [string, number | null][];

describe("lireMontant : la lecture de MontantSaisi", () => {
  it.each(item)("« %s » se lit %s", (text, expected) => {
    expect(readAmount(text)).toBe(expected);
  });
});

describe("lireMontantPositif", () => {
  it("refuse zéro, un négatif et ce qui ne se lit pas", () => {
    expect(readPositifAmount("29,50")).toBe(2950);
    expect(readPositifAmount("1.234,50")).toBe(123_450);
    for (const refuse of ["0", "-3", "abc", "1.234", ""]) expect(readPositifAmount(refuse)).toBeNull();
  });
});

describe("vers le champ de saisie", () => {
  it("versSaisie : deux décimales, sans signe, relu à l'identique", () => {
    expect(toInput(123_456)).toBe("1234,56");
    expect(toInput(1_200)).toBe("12,00");
    expect(toInput(-950)).toBe("9,50");
    for (const cents of [0, 5, 1_250, 123_456, 98_765_432]) expect(readAmount(toInput(cents))).toBe(cents);
  });

  it("versSaisieCourte : sans décimales inutiles, vide pour un montant absent", () => {
    expect(toShortInput(9_500)).toBe("95");
    expect(toShortInput(8_050)).toBe("80,5");
    expect(toShortInput(123_456)).toBe("1234,56");
    expect(toShortInput(5)).toBe("0,05");
    expect(toShortInput(-1_250)).toBe("-12,5");
    expect(toShortInput(null)).toBe("");
    expect(toShortInput(undefined)).toBe("");
    for (const cents of [0, 5, 8_050, 123_456, -1_250]) expect(readAmount(toShortInput(cents))).toBe(cents);
  });
});

describe("centsSaisis (Comptoir) : la même lecture, vide vaut zéro", () => {
  it.each(item.filter(([text]) => text.replace(/[\s\u00a0\u202f€]/g, "")))("« %s »", (text, expected) => {
    expect(centsEntered(text)).toBe(expected);
  });
  it("vide", () => {
    expect(centsEntered("")).toBe(0);
    expect(centsEntered("  ")).toBe(0);
  });
});
