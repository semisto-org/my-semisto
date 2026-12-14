import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { InstantaneDeColline } from "../../api/projectHillChart";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 3, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const JULIE = { id: 2, name: "Julie Exemple" };

const PAGE: InstantaneDeColline = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  todoset: { id: 100, title: "Tâches" },
  instantane: {
    id: 900,
    created_at: "2026-11-20T10:00:00Z",
    auteur: JULIE,
    note_html: "<p>Les plants sont arrivés.</p>",
    commentaires: 1,
    points: [{ liste_id: 200, title: "Printemps", couleur: "#15803d", position: 20 }],
  },
  commentaires: [{ id: 950, auteur: JULIE, created_at: "2026-11-20T11:00:00Z", body_html: "<p>Bien joué</p>", nature: "internal", note_vocale: null }],
  commentaires_clos: false,
  boosts: [],
  abonnes: [JULIE],
  abonne: false,
};

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub({ page = PAGE, introuvable = false }: { page?: InstantaneDeColline; introuvable?: boolean } = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(page);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      appels.push({ url, method, body, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/read")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.includes("/hill_chart/snapshots/900")) {
        return introuvable ? json({ error: { code: "not_found" } }, 404) : json({ project_hill_chart_snapshot: structuredClone(etat) });
      }
      if (method === "POST" && url.endsWith("/recordings/900/comments")) {
        etat.commentaires.push({ id: 951, auteur: JULIE, created_at: "2026-11-21T09:00:00Z", body_html: String(body?.body), nature: "internal", note_vocale: null });
        return json({ id: 951 }, 201);
      }
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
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

const CHEMIN = "/projets/7/taches/hill-chart/instantanes/900";

describe("La page de discussion d'un instantané du Hill Chart", () => {
  it("le titre prend le focus ; l'auteur, la colline, la note et le fil ; marqué lu dans le hub du projet", async () => {
    const appels = stub();
    renderPage(CHEMIN);
    const h1 = await screen.findByRole("heading", { level: 1, name: "Hill Chart" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(screen.getByText("Julie Exemple", { selector: "span.font-bold" })).toBeInTheDocument();
    expect(screen.getByTestId("hill-dot")).toHaveAttribute("data-position", "20");
    expect(screen.getByText("Les plants sont arrivés.")).toBeInTheDocument();
    expect(screen.getByText("Bien joué")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Historique de la progression" })).toHaveAttribute("href", "/projets/7/taches/hill-chart");
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/900/read"))?.hub).toBe("3"));
  });

  it("commenter : un commentaire vide est refusé, puis il part dans le hub du projet", async () => {
    const appels = stub();
    renderPage(CHEMIN);
    await screen.findByRole("heading", { level: 1, name: "Hill Chart" });
    const champ = screen.getByRole("textbox", { name: "Ajouter un commentaire" });
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris ton commentaire ou enregistre une note vocale avant de le publier.");
    expect(appels.some((a) => a.method === "POST" && a.url.includes("/comments"))).toBe(false);
    fireEvent.change(champ, { target: { value: "On continue" } });
    fireEvent.click(screen.getByRole("button", { name: "Commenter" }));
    await screen.findByText("On continue");
    expect(appels.find((a) => a.url.endsWith("/recordings/900/comments"))?.hub).toBe("3");
  });

  it("en lecture seule : le fil se lit, rien ne s'écrit", async () => {
    const lecture = structuredClone(PAGE);
    lecture.projet.writable = false;
    stub({ page: lecture });
    renderPage(CHEMIN);
    await screen.findByRole("heading", { level: 1, name: "Hill Chart" });
    expect(screen.getByText("Bien joué")).toBeInTheDocument();
    expect(screen.queryByRole("textbox", { name: "Ajouter un commentaire" })).not.toBeInTheDocument();
  });

  it("introuvable : le dit, avec le chemin du retour", async () => {
    stub({ introuvable: true });
    renderPage(CHEMIN);
    await screen.findByRole("heading", { level: 1, name: "Mise à jour introuvable" });
    expect(screen.getByRole("link", { name: "Voir le Hill Chart du projet" })).toHaveAttribute("href", "/projets/7/taches/hill-chart");
  });
});
