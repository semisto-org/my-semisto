import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { initials } from "./Avatar";
import { PoleChip } from "./PoleChip";
import { Empty } from "./Empty";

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

describe("Empty", () => {
  it("cache le tiret au lecteur d'écran et lui dit « non renseigné »", () => {
    const { container } = render(<Empty />);
    expect(container.querySelector('[aria-hidden="true"]')?.textContent).toBe("–");
    expect(screen.getByText("non renseigné")).toHaveClass("sr-only");
  });

  it("dit la raison du vide quand on la lui donne", () => {
    render(<Empty label="sans objet" />);
    expect(screen.getByText("sans objet")).toHaveClass("sr-only");
  });
});
