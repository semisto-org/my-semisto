import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { attendreFocus } from "../../test/attentes";
import { stubSemos } from "../../test/semosStub";

// Une nouvelle fictive.
const NOUVELLE = {
  id: 50, title: "Nouvelles de novembre", published_on: "2026-11-02", byline: "2 novembre 2026 · par Camille Essai",
  body_html: "<h1>Les plantations</h1><p>Les haies sont en terre. <a href=\"https://exemple.org\">Les photos</a>.</p><script>alert(1)</script>",
};

function renderPage(entry = "/news/50") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Une nouvelle du mois", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("tout le message : le titre prend le focus, l'auteur et la date, le corps assaini sous le titre", async () => {
    stubSemos((url) => (url.endsWith("/my/news/50") ? { status: 200, body: { my_news: NOUVELLE } } : undefined));
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Nouvelles de novembre" });
    expect(screen.getByText("Les nouvelles du mois")).toBeInTheDocument();
    expect(screen.getByText("2 novembre 2026 · par Camille Essai")).toBeInTheDocument();
    // Un titre écrit dans le message passe sous celui de la page.
    expect(screen.getByRole("heading", { level: 2, name: "Les plantations" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Les photos" })).toHaveAttribute("href", "https://exemple.org");
    expect(document.querySelector("article script")).toBeNull();
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: "Accueil" })).toHaveAttribute("href", "/");
  });

  it("une nouvelle qu'on ne peut pas lire : introuvable", async () => {
    stubSemos(() => ({ status: 404, body: { error: { code: "not_found" } } }));
    renderPage("/news/51");
    await attendreFocus("heading", { level: 1, name: "Nouvelle introuvable" });
  });
});
