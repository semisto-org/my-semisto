import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { OutilsEquipe } from "../../api/outils";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const OUTILS: OutilsEquipe = {
  title: "Outils d'équipe",
  subtitle: "Les outils dont toute l'équipe se sert, sans accès particulier.",
  tools: [
    {
      key: "polls",
      title: "Sondages",
      description: "Trouver une date ou recueillir des avis.",
      href: "/app/outils/sondages",
      badge: "1 ouvert",
    },
  ],
};

function stub(reponse: () => Promise<Response>) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(me), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/my/outils")) return reponse();
      return Promise.resolve(
        new Response(JSON.stringify({ sondages: { compte: "", sous_titre: "", actions: { nouveau: "", outils: "/app/outils" }, sondages: [] } })),
      );
    }),
  );
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Outils d'équipe", () => {
  it("une tuile par outil, avec son compte de sondages ouverts ; elle mène à sa sous-page dans l'app", async () => {
    stub(() => Promise.resolve(new Response(JSON.stringify({ outils: OUTILS }), { status: 200 })));
    const router = renderPage("/outils");
    await waitFor(() => expect(document.activeElement?.textContent).toBe("Outils d'équipe"));
    expect(screen.getByText("Les outils dont toute l'équipe se sert, sans accès particulier.")).toBeTruthy();
    const tuile = screen.getByTestId("outil-polls");
    expect(tuile.getAttribute("href")).toBe("/outils/sondages");
    expect(tuile.textContent).toContain("Sondages");
    expect(screen.getByTestId("outil-polls-badge").textContent).toBe("1 ouvert");
    fireEvent.click(tuile);
    await waitFor(() => expect(router.state.location.pathname).toBe("/outils/sondages"));
  });

  it("un échec se dit, avec « Réessayer »", async () => {
    stub(() => Promise.resolve(new Response(JSON.stringify({ error: { code: "boom" } }), { status: 500 })));
    renderPage("/outils");
    expect((await screen.findByRole("alert", {}, { timeout: 4000 })).textContent).toContain("Impossible de charger les outils d'équipe.");
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeTruthy();
  });
});
