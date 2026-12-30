import { describe, expect, it } from "vitest";
import { rowDate, dateSemos, nextDay, amount } from "./semos";

// Valeurs relevées sur `Semos.amount` et `Semos.date` (Ruby), à l'octet près :
// espace fine insécable U+202F pour les milliers, signe moins U+2212.
describe("format des Semos, comme la v1", () => {
  it("montants", () => {
    expect(amount(0)).toBe("0");
    expect(amount(500)).toBe("5");
    expect(amount(50)).toBe("0,5");
    expect(amount(7)).toBe("0,07");
    expect(amount(105)).toBe("1,05");
    expect(amount(110)).toBe("1,1");
    expect(amount(100000)).toBe("1\u202f000");
    expect(amount(123456789)).toBe("1\u202f234\u202f567,89");
    expect(amount(-500)).toBe("\u22125");
    expect(amount(-123456)).toBe("\u22121\u202f234,56");
  });

  it("montants signés : « + » devant un crédit, rien devant zéro", () => {
    expect(amount(250, { sign: true })).toBe("+2,5");
    expect(amount(-250, { sign: true })).toBe("\u22122,5");
    expect(amount(0, { sign: true })).toBe("0");
  });

  it("dates", () => {
    expect(rowDate("2026-11-01")).toBe("1 novembre 2026");
    expect(dateSemos("2026-11-01")).toBe("1er novembre 2026");
    expect(dateSemos("2026-08-14", { annee: false })).toBe("14 août");
    expect(nextDay("2026-12-31")).toBe("2027-01-01");
  });
});
