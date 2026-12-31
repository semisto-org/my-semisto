import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { AgendaEvent } from "./AgendaEvent";
import { initial } from "./Avatar";
import { PoleChip, poleFromKey } from "./PoleChip";
import { Empty } from "./Empty";

describe("initials", () => {
  it("prend le prénom et le nom, comme la v1", () => {
    expect(initial("Léa Martin")).toBe("LM");
    expect(initial("Marie-Claire Van den Berg")).toBe("MB");
    expect(initial("Mohammad")).toBe("MO");
    expect(initial("")).toBe("?");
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

describe("AgendaEvent", () => {
  it("pose teinte, contour et texte du pôle sur une carte arrondie sans contour périphérique", () => {
    render(<AgendaEvent heading="Atelier" hour="10:00" pole="academy" label="Atelier, 10:00" href="/open/recording/1" />);
    const block = screen.getByRole("link", { name: "Atelier, 10:00" });
    expect(block).toHaveClass("agenda-evenement", "rounded-md");
    expect(block.getAttribute("style")).toContain("var(--color-pole-academy-teinte)");
    expect(block.getAttribute("style")).toContain("var(--color-pole-academy-fort)");
    expect(block.getAttribute("style")).toContain("var(--color-pole-academy-texte)");
    expect(block).toHaveTextContent("Atelier");
    expect(block).toHaveTextContent("10:00");
  });

  it("montre un cercle vert qui pulse quand l'événement est en cours", () => {
    render(<AgendaEvent heading="Réunion" hour="10:00" pole="asso" label="Réunion, 10:00, en cours" href="/open/recording/2" ongoing />);
    const block = screen.getByRole("link", { name: "Réunion, 10:00, en cours" });
    expect(block).toHaveAttribute("data-ongoing", "true");
    expect(block.querySelector("[data-testid=agenda-en-cours]")).toHaveClass("agenda-en-cours-point");
  });

  it("une réunion démarrée montre le cercle sans l'anneau de la fenêtre horaire", () => {
    render(<AgendaEvent heading="Test" pole="asso" size="compact" inProgressMeeting label="Test, réunion en cours" href="/open/recording/8" />);
    const block = screen.getByRole("link", { name: "Test, réunion en cours" });
    expect(block).not.toHaveAttribute("data-ongoing");
    expect(block).toHaveAttribute("data-ongoing-meeting", "true");
    expect(block.querySelector("[data-testid=agenda-en-cours]")).toHaveClass("agenda-en-cours-point");
  });

  it("une réunion annulée ne montre pas le cercle", () => {
    render(<AgendaEvent heading="Test" pole="asso" inProgressMeeting cancelled label="Annulé : Test" />);
    expect(screen.getByRole("group", { name: "Annulé : Test" }).querySelector("[data-testid=agenda-en-cours]")).toBeNull();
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
