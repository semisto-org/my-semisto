import { describe, expect, it } from "vitest";
import { dateLigne, dateSemos, lendemain, montant } from "./format";

// Valeurs relevées sur `Semos.amount` et `Semos.date` (Ruby), à l'octet près :
// espace fine insécable U+202F pour les milliers, signe moins U+2212.
describe("format des Semos, comme la v1", () => {
  it("montants", () => {
    expect(montant(0)).toBe("0");
    expect(montant(500)).toBe("5");
    expect(montant(50)).toBe("0,5");
    expect(montant(7)).toBe("0,07");
    expect(montant(105)).toBe("1,05");
    expect(montant(110)).toBe("1,1");
    expect(montant(100000)).toBe("1\u202f000");
    expect(montant(123456789)).toBe("1\u202f234\u202f567,89");
    expect(montant(-500)).toBe("\u22125");
    expect(montant(-123456)).toBe("\u22121\u202f234,56");
  });

  it("montants signés : « + » devant un crédit, rien devant zéro", () => {
    expect(montant(250, { signe: true })).toBe("+2,5");
    expect(montant(-250, { signe: true })).toBe("\u22122,5");
    expect(montant(0, { signe: true })).toBe("0");
  });

  it("dates", () => {
    expect(dateLigne("2026-11-01")).toBe("1 novembre 2026");
    expect(dateSemos("2026-11-01")).toBe("1er novembre 2026");
    expect(dateSemos("2026-08-14", { annee: false })).toBe("14 août");
    expect(lendemain("2026-12-31")).toBe("2027-01-01");
  });
});
