import { cleanup, fireEvent, screen, waitFor, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { SettingsOverview } from "../../api/hubSettings";
import { renderPage, stub } from "../../test/hubSettings";

// Fictitious hub.
const URL = "/api/v1/my/hub/settings/overview";

const overview: SettingsOverview = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "hub",
      libelle: "Le hub",
      entrees: [
        { cle: "general", libelle: "Général", url: "/app/hub/settings" },
        { cle: "language", libelle: "Langue", url: "/app/hub/settings/language" },
        { cle: "conges", libelle: "Congés scolaires", url: "/app/conges-scolaires" },
      ],
    },
    {
      cle: "semos",
      libelle: "Semos et Marketplace",
      entrees: [
        { cle: "debouches", libelle: "Débouchés Semos", url: "/app/hub/reglages/semos-outlets" },
        { cle: "marketplace", libelle: "Marketplace", url: "/app/hub/reglages/marketplace" },
      ],
    },
    { cle: "vide", libelle: "Vide", entrees: [{ cle: "general", libelle: "Général", url: "/app/hub/settings" }] },
  ],
  states: {
    language: { text: "Français", attention: false },
    marketplace: { text: "2 annonces à relire", attention: true },
  },
};

describe("Réglages du hub : Général", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("one tile per section, grouped as the navigation, with the state v1 showed", async () => {
    stub({ responses: { [`GET ${URL}`]: [{ hub_settings_overview: overview }, 200] } });
    renderPage("/hub/settings");
    expect(await screen.findByRole("heading", { level: 1, name: "Général" })).toBeInTheDocument();
    const hub = await screen.findByRole("region", { name: "Le hub" });
    expect(within(hub).getAllByRole("link").map((l) => l.textContent)).toEqual(["LangueFrançais", "Congés scolaires"]);
    expect(within(hub).getByRole("link", { name: "Langue, Français" })).toHaveAttribute("href", "/hub/settings/language");
    const semos = screen.getByRole("region", { name: "Semos et Marketplace" });
    expect(within(semos).getByRole("link", { name: "Marketplace, 2 annonces à relire" })).toBeInTheDocument();
    expect(screen.getByTestId("state-marketplace")).toHaveClass("font-bold");
    expect(within(semos).getByRole("link", { name: "Débouchés Semos" })).toBeInTheDocument();
    // A group holding only this page shows no empty section.
    expect(screen.queryByRole("region", { name: "Vide" })).toBeNull();
    // The navigation marks this page; the breadcrumb leads here.
    expect(screen.getAllByTestId("entree-general")[0]).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Réglages du hub" })).toHaveAttribute("href", "/hub/settings");
  });

  it("a tile opens its section in the app", async () => {
    stub({ responses: { [`GET ${URL}`]: [{ hub_settings_overview: overview }, 200] } });
    const router = renderPage("/hub/settings");
    fireEvent.click(await screen.findByTestId("tile-language"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/hub/settings/language"));
  });

  it("a member who is not admin: the reserved access, no request", async () => {
    const { calls } = stub({ role: "member" });
    renderPage("/hub/settings");
    expect(await screen.findByText("Accès réservé")).toBeInTheDocument();
    expect(calls.some((c) => c.url === URL)).toBe(false);
  });
});
