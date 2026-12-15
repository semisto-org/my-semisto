import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import { AgendaEvent } from "./AgendaEvent";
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

describe("AgendaEvent", () => {
  it("pose teinte, contour et texte du pôle sur une carte arrondie sans contour périphérique", () => {
    render(<AgendaEvent titre="Atelier" heure="10:00" pole="academy" label="Atelier, 10:00" href="/ouvrir/recording/1" />);
    const bloc = screen.getByRole("link", { name: "Atelier, 10:00" });
    expect(bloc).toHaveClass("agenda-evenement", "rounded-md");
    expect(bloc.getAttribute("style")).toContain("var(--color-pole-academy-teinte)");
    expect(bloc.getAttribute("style")).toContain("var(--color-pole-academy-fort)");
    expect(bloc.getAttribute("style")).toContain("var(--color-pole-academy-texte)");
    expect(bloc).toHaveTextContent("Atelier");
    expect(bloc).toHaveTextContent("10:00");
  });

  it("montre un cercle vert qui pulse quand l'événement est en cours", () => {
    render(<AgendaEvent titre="Réunion" heure="10:00" pole="asso" label="Réunion, 10:00, en cours" href="/ouvrir/recording/2" ongoing />);
    const bloc = screen.getByRole("link", { name: "Réunion, 10:00, en cours" });
    expect(bloc).toHaveAttribute("data-ongoing", "true");
    expect(bloc.querySelector("[data-testid=agenda-en-cours]")).toHaveClass("agenda-en-cours-point");
  });

  it("une réunion démarrée montre le cercle sans l'anneau de la fenêtre horaire", () => {
    render(<AgendaEvent titre="Test" pole="asso" taille="compact" reunionEnCours label="Test, réunion en cours" href="/ouvrir/recording/8" />);
    const bloc = screen.getByRole("link", { name: "Test, réunion en cours" });
    expect(bloc).not.toHaveAttribute("data-ongoing");
    expect(bloc).toHaveAttribute("data-reunion-en-cours", "true");
    expect(bloc.querySelector("[data-testid=agenda-en-cours]")).toHaveClass("agenda-en-cours-point");
  });

  it("une réunion annulée ne montre pas le cercle", () => {
    render(<AgendaEvent titre="Test" pole="asso" reunionEnCours cancelled label="Annulé : Test" />);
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
