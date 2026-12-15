import { describe, expect, it } from "vitest";
import { hauteurColline } from "./Colline";

describe("Courbe de colline", () => {
  it("plate aux bouts, au sommet au milieu (smoothstep v1)", () => {
    expect(hauteurColline(0)).toBe(0);
    expect(hauteurColline(100)).toBe(0);
    expect(hauteurColline(50)).toBe(1);
    expect(hauteurColline(25)).toBeCloseTo(0.5, 5);
  });
});
