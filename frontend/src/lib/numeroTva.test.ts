import { describe, expect, it } from "vitest";
import { erreurTva, MESSAGES_TVA, normaliserTva } from "./numeroTva";

describe("le n° de TVA, comme la v1", () => {
  it("se normalise : majuscules sans séparateurs, BE ajouté, 0 de tête d'un ancien numéro belge", () => {
    expect(normaliserTva(" be 0790.631.657 ")).toBe("BE0790631657");
    expect(normaliserTva("0790631657")).toBe("BE0790631657");
    expect(normaliserTva("790631657")).toBe("BE0790631657");
    expect(normaliserTva("fr 12 345678901")).toBe("FR12345678901");
    expect(normaliserTva(" .- ")).toBeNull();
  });

  it("se contrôle : la clé belge modulo 97, la forme des autres", () => {
    expect(erreurTva("BE0790631657")).toBeNull();
    expect(erreurTva("BE0790631658")).toBe(MESSAGES_TVA.cle);
    expect(erreurTva("BE2790631657")).toBe(MESSAGES_TVA.belge);
    expect(erreurTva("FR12345678901")).toBeNull();
    expect(erreurTva("F1")).toBe(MESSAGES_TVA.forme);
  });
});
