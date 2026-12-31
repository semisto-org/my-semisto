import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TemplateSettings, ListTemplateSettings, ProjectSettings } from "../../api/hubSettingsScreens";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

// Les écrans Projets du hub, Modèles de projet et Modèles de liste (C6,
// partie B). Personnes fictives, hub fictif.

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const FRAME = {
  hub: { id: 1, name: "Semisto Wallonie" },
  navigation: [
    {
      key: "hub",
      label: "Le hub",
      entries: [
        { key: "poles", label: "Pôles", url: "/app/hub/settings/poles" },
        { key: "outils", label: "Outils", url: "/app/hub/settings/tools" },
        { key: "categories_messages", label: "Catégories de messages", url: "/app/hub/settings/message-categories" },
        { key: "types_reunion", label: "Types de réunion", url: "/app/hub/settings/meeting-types" },
      ],
    },
  ],
};

const project = (id: number, name: string, access: "all_access" | "invite_only", extra = {}) => ({
  id, name: name, page: `/app/projects/${id}`, settings_url: `/app/projects/${id}/settings`, pole: null, access: access,
  members: [{ id: 1, name: "Léa Martin", role: "admin" as const }, { id: 2, name: "Tom Dupont", role: "member" as const }], nova_watch: false, time_tracking: true, featured: false, archivable: true, ...extra,
});
const PROJECTS: ProjectSettings = {
  ...FRAME,
  opened: [project(10, "Verger partagé", "all_access", { pole: "Design" }), project(11, "QG", "all_access", { featured: null, archivable: false })],
  invitation: [project(12, "Haie nourricière", "invite_only")],
  archives: [{ id: 13, name: "Ancien chantier", page: "/app/projects/13", pole: null }],
};
const TEMPLATES: TemplateSettings = {
  ...FRAME,
  templates: [
    { id: 20, name: "Plantation type", page: "/app/hub/settings/templates/20", tools: ["Messages", "Tâches"] },
    { id: 21, name: "Formation type", page: "/app/hub/settings/templates/21", tools: [] },
  ],
  archives: [{ id: 22, name: "Ancien modèle", page: "/app/hub/settings/templates/22", tools: [] }],
};
const LISTS: ListTemplateSettings = {
  ...FRAME,
  templates: [{ id: 30, name: "Plantation", description: "Les étapes", tasks: 2, rows: "Commander les plants | J-7\nPlanter | J" }],
};

type Call = { url: string; method: string; body?: unknown };
type Answers<E> = Record<string, [unknown, number, ((e: E) => void)?]>;

function stub<E>(screen: string, key: string, state: E, { role = "admin", replies: answers = {} as Answers<E> } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const r = answers[`${method} ${url}`];
      if (r) {
        if (r[1] < 300) r[2]?.(state);
        return ok(r[0], r[1]);
      }
      if (url === `/api/v1/my/hub/settings/${screen}`) return ok({ [key]: state });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const announcement = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const card = (name: string) => screen.getByRole("listitem", { name: name });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Réglages du hub : Projets du hub", () => {
  it("un membre non admin voit l'accès réservé", async () => {
    stub("projects", "hub_settings_projects", structuredClone(PROJECTS), { role: "member" });
    renderPage("/hub/settings/projects");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("les trois sections, les membres, les réglages ; la recherche filtre", async () => {
    stub("projects", "hub_settings_projects", structuredClone(PROJECTS));
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Verger partagé" });
    expect(screen.getByRole("heading", { level: 2, name: "Ouverts à tout le hub (2)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Sur invitation (1)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Archivés (1)" })).toBeInTheDocument();
    const orchard = card("Verger partagé");
    expect(orchard).toHaveTextContent("Pôle : Design");
    expect(within(orchard).getByRole("list", { name: "Membres de Verger partagé" })).toHaveTextContent("Léa Martin");
    expect(within(orchard).getByRole("button", { name: "Suivi du temps" })).toHaveAttribute("aria-pressed", "true");
    expect(within(card("QG")).queryByRole("button", { name: /Mis en avant/ })).toBeNull();
    expect(within(card("QG")).queryByRole("button", { name: /Archiver/ })).toBeNull();
    // Les réglages du projet sont la page React du projet, jamais la v1 (/projects/:id/edit).
    const settings = within(orchard).getByRole("link", { name: "Réglages du projet" });
    expect(settings.getAttribute("href")).toMatch(/^\/projects\/\d+\/settings$/);
    fireEvent.change(screen.getByLabelText("Chercher un projet"), { target: { value: "haie" } });
    expect(screen.queryByRole("heading", { level: 3, name: "Verger partagé" })).toBeNull();
    expect(screen.getByRole("heading", { level: 3, name: "Haie nourricière" })).toBeInTheDocument();
  });

  it("le rôle d'un membre dans un projet : « Admin du projet » ou « Membre » ; le dernier admin se refuse dans une alerte", async () => {
    const calls = stub("projects", "hub_settings_projects", structuredClone(PROJECTS), {
      replies: {
        "PATCH /api/v1/my/hub/settings/projects/12/members/2/role": [{}, 200, (e) => (e.invitation[0]!.members[1]!.role = "admin")],
        "PATCH /api/v1/my/hub/settings/projects/12/members/1/role": [
          { error: { code: "last_project_admin", message: "C'est le dernier admin de ce projet." } },
          422,
        ],
      },
    });
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Haie nourricière" });
    const hedge = card("Haie nourricière");
    const tom = within(hedge).getByRole("combobox", { name: "Rôle de Tom Dupont dans Haie nourricière" });
    expect(tom).toHaveValue("member");
    expect(within(tom).getAllByRole("option").map((o) => o.textContent)).toEqual(["Membre", "Admin du projet"]);
    fireEvent.change(tom, { target: { value: "admin" } });
    await waitFor(() => expect(announcement()).toHaveTextContent("Tom Dupont : Admin du projet de « Haie nourricière »."));
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ role: "admin" });
    await waitFor(() => expect(within(card("Haie nourricière")).getByRole("combobox", { name: "Rôle de Tom Dupont dans Haie nourricière" })).toHaveFocus());

    fireEvent.change(within(card("Haie nourricière")).getByRole("combobox", { name: "Rôle de Léa Martin dans Haie nourricière" }), { target: { value: "member" } });
    const alert = await within(card("Haie nourricière")).findByRole("alert");
    expect(alert).toHaveTextContent("Rôle inchangé");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("passer sur invitation : le projet change de section, le focus le suit", async () => {
    const calls = stub("projects", "hub_settings_projects", structuredClone(PROJECTS), {
      replies: { "PATCH /api/v1/hub_settings/projects/10": [{}, 200, (e) => { const [p] = e.opened.splice(0, 1); e.invitation.push({ ...p!, access: "invite_only" }); }] },
    });
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Verger partagé" });
    fireEvent.click(within(card("Verger partagé")).getByRole("button", { name: "Passer sur invitation" }));
    await waitFor(() => expect(within(card("Verger partagé")).getByRole("button", { name: "Ouvrir à tout le hub" })).toHaveFocus());
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ project: { access: "invite_only" } });
    expect(announcement()).toHaveTextContent("« Verger partagé » passe sur invitation.");
  });

  it("archiver se confirme, puis désarchiver ; un refus s'annonce dans une alerte", async () => {
    stub("projects", "hub_settings_projects", structuredClone(PROJECTS), {
      replies: {
        "POST /api/v1/hub_settings/projects/12/archive": [{}, 200, (e) => { e.invitation = []; e.archives.push({ id: 12, name: "Haie nourricière", page: "/app/projects/12", pole: null }); }],
        "POST /api/v1/hub_settings/projects/13/unarchive": [{ error: { code: "invalid", messages: ["Refusé."] } }, 422],
      },
    });
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Haie nourricière" });
    fireEvent.click(screen.getByRole("button", { name: "Archiver Haie nourricière" }));
    await waitFor(() => expect(screen.getByText(/Archiver « Haie nourricière » \?/)).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Archiver le projet" }));
    await waitFocus("heading", { level: 2, name: "Sur invitation (0)" });
    expect(screen.getByRole("button", { name: "Désarchiver Haie nourricière" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Désarchiver Ancien chantier" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Pas désarchivé : Refusé.");
    await waitFor(() => expect(alert).toHaveFocus());
  });
});

describe("Réglages du hub : Modèles de projet", () => {
  it("filtrer, renommer, mettre à la corbeille ; le focus suit", async () => {
    // Une frame peut passer avant le rendu qui rend le bouton : requestAnimationFrame immédiat.
    // Seul un effet post-commit retrouve alors « Renommer ».
    vi.stubGlobal("requestAnimationFrame", (f: FrameRequestCallback) => (f(0), 0));
    const calls = stub("templates", "hub_settings_templates", structuredClone(TEMPLATES), {
      replies: {
        "PATCH /api/v1/hub_settings/templates/20": [{}, 200, (e) => (e.templates[0]!.name = "Plantation")],
        "DELETE /api/v1/hub_settings/templates/20": [{}, 204, (e) => e.templates.splice(0, 1)],
      },
    });
    renderPage("/hub/settings/templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation type" });
    expect(card("Plantation type")).toHaveTextContent("Outils : Messages, Tâches");
    fireEvent.change(screen.getByLabelText("Filtrer les modèles"), { target: { value: "forma" } });
    expect(screen.queryByRole("heading", { level: 3, name: "Plantation type" })).toBeNull();
    fireEvent.change(screen.getByLabelText("Filtrer les modèles"), { target: { value: "" } });

    fireEvent.click(screen.getByRole("button", { name: "Renommer Plantation type" }));
    const name = within(card("Plantation type")).getByLabelText("Nouveau nom");
    await waitFor(() => expect(name).toHaveFocus());
    fireEvent.change(name, { target: { value: " " } });
    fireEvent.click(within(card("Plantation type")).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(name).toHaveAccessibleDescription("Nom du modèle : à remplir."));
    fireEvent.change(name, { target: { value: "Plantation" } });
    fireEvent.click(within(card("Plantation type")).getByRole("button", { name: "Enregistrer" }));
    await waitFocus("button", { name: "Renommer Plantation" });
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Plantation" });

    fireEvent.click(screen.getByRole("button", { name: "Mettre Plantation à la corbeille" }));
    await waitFor(() => expect(screen.getByText(/Mettre ce modèle à la corbeille \?/)).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    await waitFocus("heading", { level: 3, name: "Formation type" });
    expect(announcement()).toHaveTextContent("Il se restaure depuis la corbeille du hub.");
  });

  it("lancer un projet depuis un modèle mène au projet", async () => {
    const calls = stub("templates", "hub_settings_templates", structuredClone(TEMPLATES), {
      replies: { "POST /api/v1/projects/from_template": [{ project: { id: 99 } }, 201] },
    });
    renderPage("/hub/settings/templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation type" });
    const form = screen.getByRole("form", { name: "Lancer un projet depuis Plantation type" });
    fireEvent.change(within(form).getByLabelText("Nom du nouveau projet"), { target: { value: "Verger du Nord" } });
    fireEvent.click(within(form).getByRole("button", { name: "Lancer le projet" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/from_template"))?.body).toEqual({ template_id: 20, name: "Verger du Nord" }));
  });
});

describe("Réglages du hub : Modèles de liste", () => {
  it("les tâches dans l'ordre ; créer, avec le refus du nom vide qui se rejoue", async () => {
    const calls = stub("list-templates", "hub_settings_list_templates", structuredClone(LISTS), {
      replies: {
        "POST /api/v1/hub_settings/todolist_templates": [
          { todolist_template: { id: 31 } },
          201,
          (e) => e.templates.push({ id: 31, name: "Formation", description: "", tasks: 1, rows: "Accueillir" }),
        ],
      },
    });
    renderPage("/hub/settings/list-templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation" });
    expect(within(card("Plantation")).getByRole("list", { name: "Tâches de Plantation" })).toHaveTextContent("Commander les plants | J-7");
    const section = screen.getByRole("region", { name: "Nouveau modèle de liste" });
    const create = within(section).getByRole("button", { name: "Créer le modèle" });
    fireEvent.click(create);
    const name = within(section).getByLabelText("Nom du modèle");
    await waitFor(() => expect(name).toHaveFocus());
    const first = within(section).getByRole("alert");
    create.focus();
    fireEvent.click(create);
    await waitFor(() => expect(name).toHaveFocus());
    expect(within(section).getByRole("alert")).not.toBe(first);
    fireEvent.change(name, { target: { value: "Formation" } });
    fireEvent.change(within(section).getByLabelText("Les tâches"), { target: { value: "Accueillir" } });
    fireEvent.click(create);
    await waitFocus("heading", { level: 3, name: "Formation" });
    expect(calls.find((a) => a.method === "POST")?.body).toEqual({ todolist_template: { name: "Formation", description: "" }, items: "Accueillir" });
  });

  it("modifier puis enregistrer : le focus revient sur « Modifier », après le rendu", async () => {
    vi.stubGlobal("requestAnimationFrame", (f: FrameRequestCallback) => (f(0), 0));
    const calls = stub("list-templates", "hub_settings_list_templates", structuredClone(LISTS), {
      replies: { "PATCH /api/v1/hub_settings/todolist_templates/30": [{}, 200, (e) => (e.templates[0]!.name = "Plantation d'automne")] },
    });
    renderPage("/hub/settings/list-templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier Plantation" }));
    const name = await within(card("Plantation")).findByLabelText("Nom du modèle");
    fireEvent.change(name, { target: { value: "Plantation d'automne" } });
    fireEvent.click(within(card("Plantation")).getByRole("button", { name: "Enregistrer" }));
    await waitFocus("button", { name: "Modifier Plantation d'automne" });
    expect(calls.find((a) => a.method === "PATCH")?.body).toMatchObject({ todolist_template: { name: "Plantation d'automne" } });
    expect(announcement()).toHaveTextContent("Modèle « Plantation d'automne » enregistré.");
  });

  it("supprimer se confirme, puis le focus va au titre de la liste", async () => {
    stub("list-templates", "hub_settings_list_templates", structuredClone(LISTS), {
      replies: { "DELETE /api/v1/hub_settings/todolist_templates/30": [{}, 204, (e) => (e.templates = [])] },
    });
    renderPage("/hub/settings/list-templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation" });
    fireEvent.click(screen.getByRole("button", { name: "Supprimer Plantation" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer le modèle" }));
    await waitFocus("heading", { level: 2, name: "Modèles du hub (0)" });
  });
});
