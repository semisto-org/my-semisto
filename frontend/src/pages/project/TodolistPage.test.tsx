import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectTodolist } from "../../api/projectTodolist";
import type { ProjectTask } from "../../api/projectTodoset";
import { waitFocus } from "../../test/waitFor";

// « attente… » ne finit jamais : un fichier encore en route.
vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn(() => new Promise<string>(() => {})),
}));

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

const task = (id: number, title: string, extra: Partial<ProjectTask> = {}): ProjectTask => ({
  id,
  title,
  completed: false,
  due_on: null,
  completable: true,
  recurrence: null,
  assignees: [],
  subtasks: null,
  commentaires: 0,
  notes: false,
  ...extra,
});

const BASE: ProjectTodolist = {
  date: "2026-12-01",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false, writable: true },
  todoset: { id: 100, title: "Tâches" },
  liste: {
    id: 200,
    title: "Printemps",
    description: "Avant la reprise de végétation.",
    finished: false,
    status: "active",
    author: { id: 5, name: "Julie Exemple" },
    created_at: "2026-11-02T10:00:00Z",
    description_html: "<div>Avant la reprise de <strong>végétation</strong>.</div>",
    taches: [task(21, "Tailler les pommiers"), task(22, "Pailler les buttes")],
    groupes: [{ id: 210, title: "Semis", taches: [task(24, "Semer les fèves")] }],
    terminees: [task(25, "Nettoyer les outils", { completed: true })],
  },
  fraction: { done: 1, total: 4 },
  commentaires: [],
  boosts: [],
  subscribers: [{ id: 5, name: "Julie Exemple" }],
  abonne: false,
  edit: { description_editable: true, description_source_html: "<div>Avant la reprise de <strong>végétation</strong>.</div>" },
};

type Call = { url: string; method: string; hub: string | null; body: Record<string, unknown> | undefined };

function stub(options: { data?: ProjectTodolist; statut?: number; writingFailure?: boolean } = {}) {
  const calls: Call[] = [];
  const state = structuredClone(options.data ?? BASE);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body });
      const answer = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return answer(ME);
      if (method !== "GET" && options.writingFailure) return answer({ error: { code: "read_only_project" } }, 403);
      if (url.endsWith("/todolists/200") && method === "PATCH") {
        state.liste.title = body.title;
        if (body.description !== undefined) state.liste.description_html = body.description;
        return answer({ id: 200 });
      }
      if (url.endsWith("/recordings/200") && method === "DELETE") return answer({});
      const archive = url.match(/\/recordings\/200\/(archive|restore)$/);
      if (archive) {
        state.liste.status = archive[1] === "archive" ? "archived" : "active";
        return answer({});
      }
      const addition = url.match(/\/todolists\/(\d+)\/todos$/);
      if (addition) {
        const block = [state.liste, ...state.liste.groupes].find((b) => b.id === Number(addition[1]));
        block?.taches.push(task(900 + calls.length, body.title));
        state.fraction.total += 1;
        return answer({}, 201);
      }
      if (url.endsWith("/recordings/200/gestures")) {
        return answer({
          recording_id: 200, writable: true, movable: true, copyable: true, spotlightable: false, spotlighted: false, unspotlightable: false,
          shareable: false, minutes_only: false, public_link: null, destinations: [], events: [], notified: [],
        });
      }
      const checkmark = url.match(/\/recordings\/(\d+)$/);
      if (checkmark && method === "PATCH") {
        const i = state.liste.taches.findIndex((t) => t.id === Number(checkmark[1]));
        if (i >= 0 && body.completed) {
          state.liste.terminees.push({ ...state.liste.taches.splice(i, 1)[0]!, completed: true });
          state.fraction.done += 1;
        }
        return answer({});
      }
      if (url.includes("/my/projects/7/todolists/200")) {
        if (options.statut && options.statut !== 200) return answer({ error: { code: "not_found" } }, options.statut);
        return answer({ project_todolist: state });
      }
      return answer({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls };
}

function renderPage(entry = "/projects/7/todolists/200") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Page d'une liste de tâches", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : titre focalisé, fraction, description, tâches, groupes, accomplies visibles", async () => {
    stub();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Printemps" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/projects/7/tasks");
    expect(screen.getByText("1/4 accomplie")).toBeInTheDocument();
    expect(screen.getByText("végétation", { selector: "strong" })).toBeInTheDocument();
    const tasks = screen.getByRole("region", { name: "Tâches de la liste" });
    expect(within(tasks).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projects/7/todos/21");
    expect(within(tasks).getByRole("heading", { level: 2, name: "Semis" })).toBeInTheDocument();
    // Les accomplies, visibles sans pli comme sur la page v1.
    const completed = within(tasks).getByRole("region", { name: "Accomplies" });
    expect(within(completed).getByRole("link", { name: "Nettoyer les outils" })).toBeVisible();
    expect(screen.getByRole("button", { name: "Suivre cette liste" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });

  it("#gestes-de-l-element (lien « Déplacer ou copier » des tâches) : défile jusqu'aux gestes", async () => {
    const scroll = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = scroll;
    stub();
    renderPage("/projects/7/todolists/200#gestes-de-l-element");
    await waitFor(() => expect(scroll).toHaveBeenCalled(), { timeout: 4000 });
    expect(scroll.mock.contexts[0]).toBe(document.getElementById("gestes-de-l-element"));
    expect((scroll.mock.contexts[0] as HTMLElement).tagName).toBe("SECTION");
  });

  it("cocher et ajouter passent par les portes de l'onglet, avec le hub du projet", async () => {
    const { calls } = stub();
    renderPage();
    const tasks = await screen.findByRole("region", { name: "Tâches de la liste" });
    fireEvent.click(within(tasks).getByRole("checkbox", { name: "Tailler les pommiers" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/recordings/21") && a.method === "PATCH" && a.hub === "2")).toBe(true));
    await waitFor(() => expect(screen.getByText("2/4 accomplies")).toBeInTheDocument());

    fireEvent.click(within(tasks).getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" }));
    const field = within(tasks).getByRole("textbox", { name: "Nouvelle tâche dans la liste « Printemps »" });
    fireEvent.change(field, { target: { value: "Récolter les poires" } });
    fireEvent.submit(field);
    await waitFor(() => expect(within(tasks).getByRole("link", { name: "Récolter les poires" })).toBeInTheDocument());
    expect(calls.find((a) => a.url.endsWith("/todolists/200/todos"))).toMatchObject({ method: "POST", hub: "2", body: { title: "Récolter les poires" } });
  });

  it("modifier la liste : nom et description, puis le focus revient au bouton", async () => {
    const { calls } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    const form = screen.getByRole("form", { name: "Modifier la liste" });
    const name = within(form).getByRole("textbox", { name: "Nom de la liste" });
    expect(document.activeElement).toBe(name);
    expect(name).toHaveValue("Printemps");
    expect(within(form).getByRole("textbox", { name: "Description (facultative)" }).innerHTML).toContain("végétation");

    fireEvent.change(name, { target: { value: "" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(name).toHaveAccessibleDescription("Donne un nom à la liste.");

    fireEvent.change(name, { target: { value: "Printemps 2027" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFocus("button", { name: "Actions de la liste Printemps 2027" });
    const patch = calls.find((a) => a.url.endsWith("/todolists/200") && a.method === "PATCH");
    expect(patch).toMatchObject({ hub: "2", body: { title: "Printemps 2027" } });
    expect(String(patch?.body?.description)).toContain("végétation");
    expect(screen.getByRole("heading", { level: 1, name: "Printemps 2027" })).toBeInTheDocument();
    expect(await screen.findByText("Liste mise à jour.")).toBeInTheDocument();
  });

  it("un fichier encore en cours d'envoi : rien ne part, le message est sur l'éditeur", async () => {
    const { calls } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    const form = screen.getByRole("form", { name: "Modifier la liste" });
    fireEvent.change(within(form).getByTestId("joindre-fichier"), { target: { files: [new File(["x"], "attente.png", { type: "image/png" })] } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    const editor = within(form).getByRole("textbox", { name: "Description (facultative)" });
    expect(editor).toHaveAccessibleDescription("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    expect(editor).toHaveAttribute("aria-invalid", "true");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("une description au contenu que l'éditeur ne garde pas ne se reprend pas : seul le nom part", async () => {
    const { calls } = stub({ data: { ...BASE, edit: { description_editable: false, description_source_html: null } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    expect(screen.getByText(/La description porte un élément que cet écran ne sait pas garder/)).toBeInTheDocument();
    fireEvent.change(screen.getByRole("textbox", { name: "Nom de la liste" }), { target: { value: "Printemps bis" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/todolists/200") && a.method === "PATCH")).toBe(true));
    expect(calls.find((a) => a.url.endsWith("/todolists/200") && a.method === "PATCH")?.body).toEqual({ title: "Printemps bis" });
  });

  it("Échap ferme l'édition et rend le focus au bouton", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    fireEvent.keyDown(screen.getByRole("textbox", { name: "Nom de la liste" }), { key: "Escape" });
    await waitFocus("button", { name: "Actions de la liste Printemps" });
  });

  it("archiver puis restaurer : la pastille, l'annonce", async () => {
    const { calls } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Archiver" }));
    await waitFor(() => expect(screen.getByText("Archivée")).toBeInTheDocument());
    expect(calls.some((a) => a.url.endsWith("/recordings/200/archive") && a.method === "POST" && a.hub === "2")).toBe(true);
    expect(await screen.findByText("Liste archivée.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Restaurer" }));
    await waitFor(() => expect(screen.queryByText("Archivée")).not.toBeInTheDocument());
  });

  it("supprimer n'est offert qu'à une liste vide", async () => {
    const { calls } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    const remove = screen.getByRole("menuitem", { name: "Supprimer" });
    expect(remove).toHaveAttribute("aria-disabled", "true");
    expect(remove).toHaveAccessibleDescription("Possible quand la liste n'a plus aucune tâche.");
    fireEvent.click(remove);
    expect(screen.queryByRole("group", { name: /Supprimer la liste/ })).not.toBeInTheDocument();
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
  });

  it("supprimer une liste vide : confirmation, DELETE avec le hub du projet, retour aux tâches", async () => {
    const { calls } = stub({ data: { ...BASE, fraction: { done: 0, total: 0 } } });
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    const group = await screen.findByRole("group", { name: /Supprimer la liste « Printemps »/ });
    fireEvent.click(within(group).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/tasks"));
    expect(calls.some((a) => a.url.endsWith("/recordings/200") && a.method === "DELETE" && a.hub === "2")).toBe(true);
  });

  it("ouverte depuis Academy › Tâches (?from=academy) : le fil et la corbeille y reviennent, les tâches gardent l'origine", async () => {
    const { calls } = stub({ data: { ...BASE, fraction: { done: 0, total: 0 } } });
    const router = renderPage("/projects/7/todolists/200?from=academy");
    await waitFocus("heading", { level: 1, name: "Printemps" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy › Tâches" })).toHaveAttribute("href", "/academy/tasks");
    const tasks = screen.getByRole("region", { name: "Tâches de la liste" });
    expect(within(tasks).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projects/7/todos/21?from=academy");
    fireEvent.click(screen.getByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    const group = await screen.findByRole("group", { name: /Supprimer la liste « Printemps »/ });
    fireEvent.click(within(group).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/tasks"));
    expect(calls.some((a) => a.url.endsWith("/recordings/200") && a.method === "DELETE")).toBe(true);
  });

  it("une valeur de `depuis` autre que « academy » est ignorée : le fil reste celui du projet", async () => {
    stub();
    renderPage("/projects/7/todolists/200?from=https://exemple.org/ailleurs");
    await waitFocus("heading", { level: 1, name: "Printemps" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/projects/7/tasks");
    expect(screen.getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projects/7/todos/21");
  });

  it("supprimer puis annuler : rien ne part et le focus revient au menu", async () => {
    const { calls } = stub({ data: { ...BASE, fraction: { done: 0, total: 0 } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    const group = await screen.findByRole("group", { name: /Supprimer la liste « Printemps »/ });
    fireEvent.click(within(group).getByRole("button", { name: "Annuler" }));
    await waitFocus("button", { name: "Actions de la liste Printemps" });
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
  });

  it("projet en lecture seule : ni modifier, ni archiver, ni case, ni ajout", async () => {
    stub({ data: { ...BASE, projet: { ...BASE.projet, read_only: true, writable: false }, edit: null } });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Printemps" });
    expect(screen.queryByRole("button", { name: "Actions de la liste Printemps" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Suivre cette liste" })).not.toBeInTheDocument();
    expect(screen.queryAllByRole("checkbox")).toHaveLength(0);
    expect(screen.queryByRole("button", { name: /Ajouter une tâche/ })).not.toBeInTheDocument();
  });

  it("introuvable : le titre le dit et prend le focus", async () => {
    stub({ statut: 404 });
    renderPage();
    await waitFocus("heading", { level: 1, name: "Liste introuvable" });
    expect(screen.getByRole("link", { name: "Voir les tâches du projet" })).toHaveAttribute("href", "/projects/7/tasks");
  });
});
