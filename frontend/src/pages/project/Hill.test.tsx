import { describe, expect, it } from "vitest";
import { hillHeight } from "./Hill";

describe("Courbe de colline", () => {
  it("plate aux bouts, au sommet au milieu (smoothstep v1)", () => {
    expect(hillHeight(0)).toBe(0);
    expect(hillHeight(100)).toBe(0);
    expect(hillHeight(50)).toBe(1);
    expect(hillHeight(25)).toBeCloseTo(0.5, 5);
  });
});
