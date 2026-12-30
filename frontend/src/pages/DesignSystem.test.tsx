import { cleanup, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { renderPage, stub } from "../test/hubSettings";
import { ICON_NAMES } from "../ui/Icon";

// La page « Design system » : les jetons lus en direct et les vraies pièces de
// ui/, réservée aux admins du hub.
describe("Design system", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    document.documentElement.style.removeProperty("--color-encre");
  });

  it("un·e admin voit les jetons avec leur valeur en direct et les pièces avec leur fichier", async () => {
    stub({ role: "admin" });
    // jsdom ne charge pas app.css : on pose le jeton comme le ferait la feuille de style.
    document.documentElement.style.setProperty("--color-encre", "#2b2840");
    renderPage("/design-system");
    expect(await screen.findByRole("heading", { level: 1, name: "Design system" })).toBeInTheDocument();
    const tableOfContents = screen.getByRole("navigation", { name: "Sommaire du design system" });
    expect(within(tableOfContents).getByRole("link", { name: "Couleurs" })).toHaveAttribute("href", "#couleurs");

    const ink = document.querySelector('[data-token="color-encre"]') as HTMLElement;
    expect(ink).toHaveTextContent("#2b2840");
    // Un jeton absent de la feuille de style se dit, au lieu d'afficher une pastille vide.
    expect(document.querySelector('[data-token="color-prune"]')).toHaveTextContent("non défini");

    for (const id of ["typographie", "espacements", "rayons", "ombres", "icones", "boutons", "formulaires", "agenda"]) {
      expect(document.getElementById(id)).not.toBeNull();
    }
    expect(within(document.getElementById("icones")!).getAllByRole("listitem")).toHaveLength(ICON_NAMES.length);
    const button = document.querySelector('[data-piece=\'Button variant="primary"\']') as HTMLElement;
    expect(within(button).getByRole("button", { name: /Proposer un carnet/ })).toBeInTheDocument();
    expect(button).toHaveTextContent("ui/Button.tsx");
    expect(document.querySelector('[data-piece="RatioHeures"]')).toHaveTextContent("ui/HoursRatio.tsx");
  });

  it("un membre simple : page réservée aux admins", async () => {
    stub({ role: "member" });
    renderPage("/design-system");
    expect(await screen.findByTestId("design-system-refuse")).toHaveTextContent("réservée aux admins du hub");
    expect(screen.queryByTestId("design-system")).not.toBeInTheDocument();
  });

  it("l'ancienne adresse /styleguide mène au design system", async () => {
    stub({ role: "admin" });
    renderPage("/styleguide");
    expect(await screen.findByRole("heading", { level: 1, name: "Design system" })).toBeInTheDocument();
  });
});
