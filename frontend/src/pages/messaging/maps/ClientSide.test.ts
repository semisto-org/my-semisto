import { describe, expect, it } from "vitest";
import { addressees, shortName } from "./ClientSide";

const guest = (name: string) => ({ id: name.length, name, emails: true, last_read_at: null });

describe("the people named on the client's side", () => {
  it("shortens a person, never a group", () => {
    expect(shortName("Nora Exemple")).toBe("Nora");
    expect(shortName("Commune d'Exempleville")).toBe("Commune d'Exempleville");
    expect(shortName("Famille Exemple")).toBe("Famille Exemple");
  });
  it("stays short enough for a button", () => {
    expect(addressees([])).toBe("");
    expect(addressees([guest("Nora Exemple"), guest("Paul Exemple")])).toBe("Nora et Paul");
    expect(addressees([guest("Nora Exemple"), guest("Paul Exemple"), guest("Ana Exemple")])).toBe("Nora et 2 autres");
  });
});
