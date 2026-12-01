import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { initials } from "./Avatar";
import { PoleChip } from "./PoleChip";

describe("initials", () => {
  it("prend le prénom et le nom, comme la v1", () => {
    expect(initials("Léa Martin")).toBe("LM");
    expect(initials("Marie-Claire Van den Berg")).toBe("MB");
    expect(initials("Mohammad")).toBe("MO");
    expect(initials("")).toBe("?");
  });
});

describe("PoleChip", () => {
  it("affiche le pôle avec sa teinte et son texte", () => {
    render(<PoleChip pole="academy" />);
    const chip = screen.getByText("Academy");
    expect(chip.getAttribute("style")).toContain("var(--color-pole-academy-teinte)");
    expect(chip.getAttribute("style")).toContain("var(--color-pole-academy-texte)");
  });
});
