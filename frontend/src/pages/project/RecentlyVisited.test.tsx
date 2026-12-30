import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MyProjects, Project } from "../../api/myProjects";

// L'accueil des projets (`/projects`) : « Récemment visités ». « À lire » et les anciens pills de
// l'en-tête (Activité, Calendrier, Tous les projets) ont quitté cette page.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const project = (id: number, name: string): Project => ({
  id, name, hub_id: 1, folder_id: null, kind: "Standard", kind_key: "circle", featured: false, ouvert: false, pole: null, resume: null,
  archived: false, hq: false, member: true, starred: false, read_only: false, membres: [], membres_total: 0,
  derniere_activite: new Date().toISOString(), nouveau: false,
});

const MINE: MyProjects = {
  vue: "miens",
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  types: [{ key: "circle", label: "Standard" }],
  dossiers: [],
  accueil: {
    qg: [], mis_en_avant: [], actifs: [], modeles: [],
    recents: [{ id: 2, name: "Forêt comestible d'Erpent", hub_id: 1 }, { id: 1, name: "Verger des Sources", hub_id: 1 }],
  },
  projets: [project(1, "Verger des Sources"), project(2, "Forêt comestible d'Erpent")],
};

function stub() {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.endsWith("/my/folders")) return Promise.resolve(new Response(JSON.stringify({ my_folders: { dossiers: [] } }), { status: 200 }));
      if (url.includes("/my/messaging")) return Promise.resolve(new Response("{}", { status: 404 }));
      return Promise.resolve(new Response(JSON.stringify({ my_projects: MINE }), { status: 200 }));
    }),
  );
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/projects"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Projets : récemment visités", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("« Récemment visités » : des raccourcis vers les projets ouverts, sans pills d'en-tête", async () => {
    stub();
    renderPage();
    const recent = await screen.findByTestId("home-recents");
    expect(within(recent).getAllByRole("link").map((l) => [l.textContent, l.getAttribute("href")])).toEqual([
      ["Forêt comestible d'Erpent", "/projects/2"],
      ["Verger des Sources", "/projects/1"],
    ]);
    expect(screen.queryByTestId("home-a-lire")).not.toBeInTheDocument();
    expect(screen.queryByRole("navigation", { name: "Raccourcis" })).toBeNull();
    expect(screen.queryByTestId("home-quick-nav")).not.toBeInTheDocument();
  });
});
