import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TacheProjet, TachesDuProjet } from "../../api/projectTodoset";
import type { ProjectTodolist } from "../../api/projectTodolist";

// La section « Tâches » du collectif (hors projet) : les écrans de l'onglet Tâches
// d'un projet, servis par /my/hub_tasks, et le geste qui y range la liste d'un projet.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tache = (id: number, title: string, extra: Partial<TacheProjet> = {}): TacheProjet => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const SECTION: TachesDuProjet = {
  date: "2026-12-15",
  projet: { id: 3, name: "Tâches", hub_id: 1, archived: false, read_only: false, collectif: true, outils: {} },
  todoset: {
    id: 500,
    title: "Tâches",
    listes_terminees_affichees: false,
    destinations: [],
    personnes: [{ id: 1, name: "Léa Martin" }, { id: 2, name: "Tom Exemple" }],
    cibles: [],
    libres: { list_id: null, taches: [], terminees: [] },
    listes: [
      {
        id: 600, title: "Rangement de la grange", description: null, terminee: false,
        taches: [tache(601, "Trier les outils", { assignees: [{ id: 2, name: "Tom Exemple" }] })],
        groupes: [], terminees: [],
      },
    ],
  },
};

const LISTE_PROJET: ProjectTodolist = {
  date: "2026-12-15",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, archived: false, read_only: false, writable: true },
  todoset: { id: 100, title: "Tâches" },
  liste: {
    id: 200, title: "Printemps", description: null, terminee: false, status: "active",
    auteur: { id: 5, name: "Julie Exemple" }, created_at: "2026-11-02T10:00:00Z", description_html: null,
    taches: [tache(21, "Tailler les pommiers")], groupes: [], terminees: [],
  },
  fraction: { done: 0, total: 1 },
  commentaires: [], commentaires_clos: false, boosts: [], abonnes: [], abonne: false, edit: null,
} as unknown as ProjectTodolist;

type Appel = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub() {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, body });
      const repondre = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return repondre(ME);
      if (url.endsWith("/my/hub_tasks/todoset")) return repondre({ project_todoset: SECTION });
      if (url.endsWith("/my/hub_tasks/import") && method === "POST") return repondre({ item: { id: 200, type: "todolist", title: "Printemps", parent_id: 500 } });
      if (url.endsWith("/my/hub_tasks/todolists/200"))
        return repondre({ project_todolist: { ...LISTE_PROJET, projet: { ...LISTE_PROJET.projet, id: 3, name: "Tâches", collectif: true } } });
      if (url.endsWith("/my/projects/7/todolists/200")) return repondre({ project_todolist: LISTE_PROJET });
      if (url.match(/\/recordings\/\d+\/gestures$/)) {
        return repondre({
          recording_id: 200, writable: true, movable: false, copyable: false, spotlightable: false, spotlighted: false, unspotlightable: false,
          shareable: false, minutes_only: false, public_link: null, destinations: [], events: [], notified: [],
        });
      }
      if (url.match(/\/recordings\/\d+$/) && method === "PATCH") return repondre({});
      return repondre({ error: { code: "not_found" } }, 404);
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

describe("Tâches du collectif", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la section : son titre, ses listes, des liens sous /tasks, sans modèles ni projet", async () => {
    const appels = stub();
    renderPage("/tasks");
    expect(await screen.findByRole("heading", { level: 1, name: "Tâches" })).toBeInTheDocument();
    expect(screen.getByText(/Tous les membres actifs y ont accès/)).toBeInTheDocument();
    const liste = await screen.findByRole("region", { name: "Rangement de la grange" });
    expect(within(liste).getByRole("link", { name: "Trier les outils" })).toHaveAttribute("href", "/tasks/todos/601");
    expect(screen.queryByRole("link", { name: "Utiliser un modèle de liste" })).toBeNull();
    expect(screen.queryByRole("navigation", { name: "Onglets du projet" })).toBeNull();
    expect(appels.some((a) => a.url.endsWith("/api/v1/my/hub_tasks/todoset"))).toBe(true);
    // L'entrée de la barre latérale mène à la section.
    expect(screen.getAllByRole("link", { name: "Tâches" }).some((l) => l.getAttribute("href") === "/tasks")).toBe(true);
  });

  it("cocher passe par la porte habituelle des recordings", async () => {
    const appels = stub();
    renderPage("/tasks");
    fireEvent.click(await screen.findByRole("checkbox", { name: "Trier les outils" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/601") && a.method === "PATCH" && a.body?.completed === true)).toBe(true));
  });

  it("la liste d'un projet se déplace vers Tâches, après confirmation, et la page la suit", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/todolists/200");
    fireEvent.click(await screen.findByRole("button", { name: "Déplacer vers Tâches" }));
    expect(screen.getByText(/Elle quitte le projet avec ses groupes, ses tâches et ses commentaires/)).toBeInTheDocument();
    const boutons = screen.getAllByRole("button", { name: "Déplacer vers Tâches" });
    fireEvent.click(boutons[boutons.length - 1]!);
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks/todolists/200"));
    const envoi = appels.find((a) => a.url.endsWith("/my/hub_tasks/import"));
    expect(envoi?.body).toEqual({ recording_id: 200 });
  });
});
