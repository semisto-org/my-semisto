import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { initials } from "./Avatar";
import { PoleChip, poleFromKey } from "./PoleChip";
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

  it("prend le libellé donné et traduit la clé canonique d'un pôle en trio, l'association sinon", () => {
    expect(poleFromKey("design_lab")).toBe("design");
    expect(poleFromKey("academy")).toBe("academy");
    expect(poleFromKey("nursery")).toBe("nursery");
    expect(poleFromKey("in_situ")).toBe("heroes");
    expect(poleFromKey("transversal")).toBe("asso");
    expect(poleFromKey(undefined)).toBe("asso");
    expect(poleFromKey(null)).toBe("asso");
    render(<PoleChip pole="design" label="Design Lab" />);
    expect(screen.getByText("Design Lab").getAttribute("style")).toContain("var(--color-pole-design-teinte)");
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
