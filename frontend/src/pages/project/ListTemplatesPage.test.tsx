import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ListTemplatesView as Templates } from "../../api/projectHillChart";

const ME = {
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

const TEMPLATES: Templates = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2 },
  todoset: { id: 100, title: "Tâches" },
  can_manage: true,
  read_only: false,
  todolist_templates: [
    {
      id: 5,
      name: "Plantation",
      tasks: 7,
      items: [
        { title: "Commander les plants", offset: "J-7" },
        { title: "Planter", offset: "J" },
        { title: "Ranger", offset: null },
      ],
    },
  ],
};

type Call = { url: string; method: string; hub: string | null; body: unknown };

function stub(options: { templates?: Templates; currentHub?: number } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body });
      const answer = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) {
        return answer(
          options.currentHub ? { me: { ...ME.me, current_hub: { id: options.currentHub, name: "Hub du projet" } } } : ME,
        );
      }
      if (url.endsWith("/todolist_templates")) return answer(options.templates);
      if (url.endsWith("/template_copies")) return answer({ list: { id: 700, title: "Plantation", tasks: 2 } }, 201);
      if (url.includes("/my/projects/7/todoset")) {
        return answer({
          project_todoset: {
            date: "2026-12-01",
            project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false, tools: {} },
            todoset: null,
          },
        });
      }
      return answer({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage(entry = "/projects/7/tasks/templates") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Anciennes URLs Hill Chart", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("hill-chart redirige vers les tâches du projet", async () => {
    stub({ templates: TEMPLATES });
    const router = renderPage("/projects/7/tasks/hill-chart");
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/tasks"));
  });

  it("un instantané redirige aussi vers les tâches", async () => {
    stub({ templates: TEMPLATES });
    const router = renderPage("/projects/7/tasks/hill-chart/snapshots/900");
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/tasks"));
  });
});

describe("Utiliser un modèle de liste", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("liste les modèles avec leurs décalages et dépose celui qu'on choisit, calé sur la date d'ancrage", async () => {
    const calls = stub({ templates: TEMPLATES });
    const router = renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Modèles de listes de tâches" })).toBeInTheDocument();
    expect(await screen.findByText("7 tâches")).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: /Tâches/ })).toHaveAttribute(
      "href",
      "/projects/7/tasks",
    );
    expect(screen.getByText("J-7")).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText("Date d'ancrage"), { target: { value: "2027-03-15" } });
    fireEvent.click(screen.getByRole("button", { name: "Utiliser ce modèle : Plantation" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/tasks"));
    const sending = calls.find((a) => a.url.endsWith("/template_copies"))!;
    expect(sending.body).toEqual({ template_id: 5, anchor: "2027-03-15" });
    expect(sending.hub).toBe("2");
  });

  it("sans modèle : l'état vide, avec le lien des réglages pour un admin du hub du projet", async () => {
    stub({ templates: { ...TEMPLATES, todolist_templates: [] }, currentHub: 2 });
    renderPage();
    expect(await screen.findByTestId("template-copy-blank")).toBeInTheDocument();
    expect(await screen.findByRole("link", { name: /Créer un modèle/ })).toHaveAttribute("href", "/hub/settings/list-templates");
  });

  it("sans modèle, depuis un autre hub que celui du projet : aucun lien, une phrase", async () => {
    stub({ templates: { ...TEMPLATES, todolist_templates: [] } });
    renderPage();
    expect(await screen.findByTestId("template-copy-blank")).toBeInTheDocument();
    expect(await screen.findByText(/après être passé sur ce hub/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Créer un modèle/ })).toBeNull();
  });

  it("en lecture seule : rien à déposer", async () => {
    stub({ templates: { ...TEMPLATES, read_only: true } });
    renderPage();
    expect(await screen.findByText("Tu lis ce projet sans pouvoir y écrire.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Utiliser ce modèle/ })).toBeNull();
  });
});
