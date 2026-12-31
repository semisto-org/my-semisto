import { describe, expect, it } from "vitest";
import { vatError, VAT_MESSAGES, normalizeVat } from "./vatNumber";

describe("le n° de TVA, comme la v1", () => {
  it("se normalise : majuscules sans séparateurs, BE ajouté, 0 de tête d'un ancien numéro belge", () => {
    expect(normalizeVat(" be 0790.631.657 ")).toBe("BE0790631657");
    expect(normalizeVat("0790631657")).toBe("BE0790631657");
    expect(normalizeVat("790631657")).toBe("BE0790631657");
    expect(normalizeVat("fr 12 345678901")).toBe("FR12345678901");
    expect(normalizeVat(" .- ")).toBeNull();
  });

  it("se contrôle : la clé belge modulo 97, la forme des autres", () => {
    expect(vatError("BE0790631657")).toBeNull();
    expect(vatError("BE0790631658")).toBe(VAT_MESSAGES.key);
    expect(vatError("BE2790631657")).toBe(VAT_MESSAGES.belgian);
    expect(vatError("FR12345678901")).toBeNull();
    expect(vatError("F1")).toBe(VAT_MESSAGES.shape);
  });
});
