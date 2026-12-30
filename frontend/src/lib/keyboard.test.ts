import { describe, expect, it } from "vitest";
import { opensKeyboard } from "./keyboard";

describe("ouvreLeClavier", () => {
  it("knows which fields raise the phone keyboard", () => {
    const text = document.createElement("input");
    const checkbox = Object.assign(document.createElement("input"), { type: "checkbox" });
    const reading = Object.assign(document.createElement("textarea"), { readOnly: true });
    const zone = document.createElement("div");
    zone.contentEditable = "true";
    expect(opensKeyboard(text)).toBe(true);
    expect(opensKeyboard(document.createElement("textarea"))).toBe(true);
    expect(opensKeyboard(checkbox)).toBe(false);
    expect(opensKeyboard(reading)).toBe(false);
    expect(opensKeyboard(document.createElement("button"))).toBe(false);
    expect(opensKeyboard(null)).toBe(false);
    // jsdom has no isContentEditable: only check it does not throw.
    expect(typeof opensKeyboard(zone)).toBe("boolean");
  });
});
