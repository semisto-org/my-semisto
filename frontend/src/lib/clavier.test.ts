import { describe, expect, it } from "vitest";
import { ouvreLeClavier } from "./clavier";

describe("ouvreLeClavier", () => {
  it("knows which fields raise the phone keyboard", () => {
    const texte = document.createElement("input");
    const caseACocher = Object.assign(document.createElement("input"), { type: "checkbox" });
    const lecture = Object.assign(document.createElement("textarea"), { readOnly: true });
    const zone = document.createElement("div");
    zone.contentEditable = "true";
    expect(ouvreLeClavier(texte)).toBe(true);
    expect(ouvreLeClavier(document.createElement("textarea"))).toBe(true);
    expect(ouvreLeClavier(caseACocher)).toBe(false);
    expect(ouvreLeClavier(lecture)).toBe(false);
    expect(ouvreLeClavier(document.createElement("button"))).toBe(false);
    expect(ouvreLeClavier(null)).toBe(false);
    // jsdom has no isContentEditable: only check it does not throw.
    expect(typeof ouvreLeClavier(zone)).toBe("boolean");
  });
});
