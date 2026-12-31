import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Destinations, ProjectTodo } from "../../api/projectTodo";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [
      { id: 1, name: "Semisto Wallonie", role: "member", default: true },
      { id: 3, name: "Semisto Catalunya", role: "member", default: false },
    ],
    grants: [],
  },
};

const LEA = { id: 1, name: "Léa Martin" };
const JULIE = { id: 2, name: "Julie Exemple" };
const TOM = { id: 4, name: "Tom Dupont" };

const OPTIONS = [
  { value: "none", label: "Ne pas répéter" },
  { value: "daily", label: "Tous les jours" },
  { value: "weekly", label: "Toutes les semaines" },
];

const DATA: ProjectTodo = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, archived: false, writable: true },
  todoset: { id: 70, title: "Tâches" },
  list: { id: 71, title: "Plantation" },
  group: null,
  parent_todo: null,
  todo: {
    id: 101,
    title: "Commander les plants",
    status: "active",
    completed: false,
    completed_at: null,
    completer: null,
    creator: JULIE,
    created_at: "2026-11-20T10:00:00Z",
    due_on: "2026-12-15",
    notes_html: "<div><p>Voir <strong>la pépinière</strong>.</p></div>",
    notes_editable: true,
    notes_source_html: "<div><p>Voir <strong>la pépinière</strong>.</p></div>",
    assignees: [JULIE],
    completion_watchers: [],
    recurrence: null,
    repeat: { rule: "none", until: null, options: OPTIONS },
    up_next: { on: false },
    nest_hosts: [
      { id: 102, title: "Préparer le sol" },
      { id: 103, title: "Choisir les essences" },
    ],
  },
  subtasks: [{ id: 111, title: "Faire la liste", completed: true, due_on: null, assignees: [] }],
  comments: [{ id: 201, author: JULIE, created_at: "2026-11-21T08:30:00Z", body_html: "<p>J'appelle <em>demain</em>.</p>", voice_note: null, boosts: [], can_boost: true, can_edit: false, can_trash: false, bookmarked: false, notified: [] }],
  boosts: [{ id: 5, content: "🌱", author: JULIE }],
  subscribers: [JULIE],
  subscribed: false,
  people: [LEA, JULIE, TOM],
};

const DESTINATIONS: Destinations = {
  move: [
    { project: { id: 7, name: "Forêt comestible d'Erpent" }, entries: [{ id: 72, label: "Entretien" }] },
    { project: { id: 8, name: "Verger de Namur" }, entries: [{ id: 81, label: "Greffes" }] },
  ],
  copy: [{ project: { id: 7, name: "Forêt comestible d'Erpent" }, entries: [{ id: 71, label: "Plantation" }] }],
};

type Call = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub(departure: ProjectTodo | number = DATA, { refusal: refusal }: { refusal?: { status: number; code: string } } = {}) {
  const calls: Call[] = [];
  const state = typeof departure === "number" ? null : structuredClone(departure);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      calls.push({ url, method, body: init.body ? JSON.parse(init.body as string) : undefined, hub: headers["X-Hub-Id"] });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (method !== "GET" && refusal) return json({ error: { code: refusal.code } }, refusal.status);
      if (url.endsWith("/destinations")) return json({ destinations: DESTINATIONS });
      if (url.includes("/todosets") || url.includes("/my/projects/7/todos?") || url.endsWith("/my/projects/7/tasks")) return json({});
      if (!state) return json({ error: { code: "not_found" } }, departure as number);
      if (url.match(/\/todos\/\d+$/) && method === "PATCH") {
        const body = JSON.parse(init.body as string);
        const target = Number(url.split("/").pop());
        if (target === state.todo.id) {
          if (body.title) state.todo.title = body.title;
          if ("completed" in body) state.todo.completed = body.completed;
          if (body.assignee_ids) state.todo.assignees = state.people.filter((p) => body.assignee_ids.includes(p.id));
        } else {
          const s = state.subtasks.find((x) => x.id === target)!;
          s.completed = body.completed;
        }
        return json(body.assignee_ids?.includes(TOM.id) ? { absent_assignees: [{ id: 4, name: "Tom Dupont", back_on: "2026-12-10" }] } : {});
      }
      if (url.endsWith("/subtasks") && method === "POST") {
        state.subtasks.push({ id: 112, title: JSON.parse(init.body as string).title, completed: false, due_on: null, assignees: [] });
        return json({ id: 112 }, 201);
      }
      const action = url.match(/\/recordings\/101\/(archive|restore|up_next)$/);
      if (action) {
        if (action[1] === "archive") state.todo.status = "archived";
        else if (action[1] === "restore") state.todo.status = "active";
        else if (state.todo.up_next) state.todo.up_next.on = method === "POST";
        return json({}, method === "POST" ? 201 : 200);
      }
      if (url.endsWith("/todos/101/nest")) {
        const host = state.todo.nest_hosts.find((h) => h.id === JSON.parse(init.body as string).host_id)!;
        state.parent_todo = host;
        state.todo.nest_hosts = [];
        return json({});
      }
      if (url.endsWith("/move")) return json({ id: 101 });
      if (method === "DELETE" && url.endsWith("/recordings/101")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/my/projects/7/todos/101")) return json({ project_todo: structuredClone(state) });
      if (url.endsWith("/my/projects/8/todos/101"))
        return json({
          project_todo: { ...structuredClone(state), project: { ...state.project, id: 8, name: "Verger de Namur" }, list: { id: 81, title: "Greffes" } },
        });
      return json({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const announcement = (text: string) => waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === text)).toBe(true));

async function openMenu() {
  const button = await screen.findByRole("button", { name: "Plus d'actions" });
  fireEvent.click(button);
  const menu = await screen.findByRole("menu", { name: "Plus d'actions" });
  return { button: button, menu };
}

describe("Page d'une tâche", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les gestes d'organisation sont derrière ··· en haut à droite, pas en ligne toujours visible", async () => {
    stub();
    renderPage("/projects/7/todos/101");
    await screen.findByRole("button", { name: "Plus d'actions" });
    for (const name of ["Déplacer", "Copier", "Ranger sous une tâche…", "Mettre dans les tâches prioritaires", "Archiver", "Mettre à la corbeille"]) {
      expect(screen.queryByRole("button", { name: name })).toBeNull();
      expect(screen.queryByRole("menuitem", { name: name })).toBeNull();
    }
    const { menu } = await openMenu();
    expect(within(menu).getByRole("menuitem", { name: "Déplacer" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Copier" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Ranger sous une tâche…" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Mettre dans les tâches prioritaires" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Archiver" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Mettre à la corbeille" })).toBeInTheDocument();
  });

  it("lien direct #comment-<id> (LienV2) : défilement et focus sur le commentaire de la tâche", async () => {
    const scrolled = vi.fn();
    Element.prototype.scrollIntoView = scrolled;
    stub();
    renderPage("/projects/7/todos/101#comment-201");
    await waitFor(() => expect(document.activeElement?.id).toBe("comment-201"));
    expect(scrolled).toHaveBeenCalledTimes(1);
  });

  it("montre la tâche : titre, fil d'Ariane, assignées, notes, sous-tâches, commentaires", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(calls.some((a) => a.url.endsWith("/api/v1/my/projects/7/todos/101"))).toBe(true);
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: /Tâches/ })).toHaveAttribute("href", "/projects/7/tasks");
    expect(ariane).toHaveTextContent(/Forêt comestible d'Erpent · Plantation/);
    // La liste mène à sa page v2.
    expect(within(ariane).getByRole("link", { name: "Plantation" })).toHaveAttribute("href", "/projects/7/todolists/71");
    expect(screen.getByRole("button", { name: "Marquer comme accomplie" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByText("la pépinière").tagName).toBe("STRONG");

    const under = screen.getByRole("region", { name: /Sous-tâches/ });
    expect(within(under).getByRole("checkbox", { name: "Faire la liste" })).toHaveAttribute("aria-checked", "true");
    expect(within(under).getByRole("link", { name: "Faire la liste" })).toHaveAttribute("href", "/projects/7/todos/111");

    const thread = screen.getByRole("region", { name: "Commentaires" });
    expect(within(thread).getByText("demain").tagName).toBe("EM");
    expect(screen.getByText("1 personne sera prévenue quand quelqu'un commentera.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });

  it("à l'impression : le fil d'Ariane et les boutons de modification ne sortent pas", async () => {
    stub();
    renderPage("/projects/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByRole("navigation", { name: "Fil d'Ariane" })).toHaveClass("print:hidden");
    expect(screen.getByRole("button", { name: "Modifier le libellé" })).toHaveClass("print:hidden");
  });

  it("accomplir puis rouvrir passe par PATCH /todos/:id dans le hub du projet", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    fireEvent.click(await screen.findByRole("button", { name: "Marquer comme accomplie" }));
    await announcement("Tâche accomplie.");
    const sending = calls.find((a) => a.method === "PATCH")!;
    expect(sending.url).toMatch(/\/api\/v1\/todos\/101$/);
    expect(sending.hub).toBe("3");
    expect(sending.body).toEqual({ completed: true });
    const button = await screen.findByRole("button", { name: "Tâche accomplie" });
    expect(button).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(button);
    await announcement("Tâche rouverte.");
  });

  it("renommer : un titre vide est refusé, puis le titre enregistré reprend le focus", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier le libellé" }));
    const field = screen.getByLabelText("Titre de la tâche");
    fireEvent.change(field, { target: { value: "   " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Le titre ne peut pas être vide.");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(field, { target: { value: "Commander les plants racines nues" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const title = await screen.findByRole("heading", { level: 1, name: "Commander les plants racines nues" });
    await waitFor(() => expect(document.activeElement).toBe(title));
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({ title: "Commander les plants racines nues" });
  });

  it("double-clic sur le titre : édition inline, enregistrement au blur", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    const title = await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    fireEvent.doubleClick(title);
    const field = screen.getByLabelText("Titre de la tâche");
    expect(field).toHaveFocus();
    fireEvent.change(field, { target: { value: "Commander les plants racines nues" } });
    fireEvent.blur(field);
    const fresh = await screen.findByRole("heading", { level: 1, name: "Commander les plants racines nues" });
    await waitFor(() => expect(document.activeElement).toBe(fresh));
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({ title: "Commander les plants racines nues" });
  });

  it("assigner avec le sélecteur cherchable et dire qui est absent", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier : Assignée à" }));
    fireEvent.change(screen.getByRole("searchbox", { name: /Ajouter quelqu'un/ }), { target: { value: "tom" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter Tom Dupont" }));
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() =>
      expect(
        screen
          .getAllByRole("status")
          .some((s) => /^Assignation enregistrée\. Tom Dupont est absent·e, de retour le jeudi 10 décembre\.$/.test(s.textContent ?? "")),
      ).toBe(true),
    );
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({ assignee_ids: [2, 4] });
    // Focus comes back to the field's button, never left on <body>.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Modifier : Assignée à" })));
  });

  it("ajouter une sous-tâche, puis la cocher par son propre PATCH", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    const field = await screen.findByLabelText("Nouvelle sous-tâche");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    const first = screen.getByRole("alert");
    expect(first).toHaveTextContent("Écris le titre de la sous-tâche.");
    // The same refusal again is a new alert, so it is read again.
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Écris le titre de la sous-tâche.");
    expect(screen.getByRole("alert")).not.toBe(first);
    fireEvent.change(field, { target: { value: "Appeler la pépinière" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await announcement("Sous-tâche « Appeler la pépinière » ajoutée.");
    const addition = calls.find((a) => a.url.endsWith("/recordings/101/subtasks"))!;
    expect(addition).toMatchObject({ method: "POST", hub: "3", body: { title: "Appeler la pépinière" } });
    expect(field).toHaveValue("");

    fireEvent.click(await screen.findByRole("checkbox", { name: "Appeler la pépinière" }));
    await announcement("« Appeler la pépinière » accomplie.");
    expect(calls.find((a) => a.method === "PATCH")!.url).toMatch(/\/todos\/112$/);
  });

  it("déplacer vers un autre projet : la page suit la tâche", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/todos/101");
    const { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Déplacer" }));
    const list = await screen.findByLabelText("Déplacer vers");
    expect(within(list).getByRole("group", { name: "Verger de Namur" })).toBeInTheDocument();
    fireEvent.click(within(list.closest("form")!).getByRole("button", { name: "Déplacer" }));
    const refusal = screen.getByRole("alert");
    expect(refusal).toHaveTextContent("Choisis une liste.");
    expect(list).toHaveAttribute("aria-invalid", "true");
    expect(list.getAttribute("aria-describedby")).toBe(refusal.id);
    fireEvent.change(list, { target: { value: "81" } });
    fireEvent.click(within(list.closest("form")!).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/8/todos/101"));
    await announcement("Tâche déplacée dans Greffes (Verger de Namur).");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Commander les plants" })));
    expect(calls.find((a) => a.url.endsWith("/recordings/101/move"))).toMatchObject({ method: "PATCH", hub: "3", body: { destination_parent_id: 81 } });
  });

  it("mettre à la corbeille demande confirmation, puis renvoie à l'onglet Tâches", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/todos/101");
    const { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre à la corbeille" }));
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/tasks"));
    await announcement("« Commander les plants » est à la corbeille.");
    expect(calls.find((a) => a.method === "DELETE")).toMatchObject({ hub: "3" });
    expect(calls.find((a) => a.method === "DELETE")!.url).toMatch(/\/recordings\/101$/);
  });

  it("archiver puis restaurer la tâche (v1 « Archiver » du menu ···) : POST dans le hub du projet, annoncé, le focus revient au ···", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    let { button: button, menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Archiver" }));
    await announcement("« Commander les plants » est archivée.");
    expect(calls.find((a) => a.method === "POST" && a.url.endsWith("/recordings/101/archive"))).toMatchObject({ hub: "3" });
    expect(screen.getByText("Archivée")).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(button));
    ({ button: button, menu } = await openMenu());
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Restaurer" }));
    await announcement("« Commander les plants » est restaurée.");
    expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/recordings/101/restore"))).toBe(true);
    await waitFor(() => expect(document.activeElement).toBe(button));
  });

  it("un archivage refusé est dit sur le ···, qui reprend le focus", async () => {
    stub(DATA, { refusal: { status: 403, code: "read_only_project" } });
    renderPage("/projects/7/todos/101");
    const { button: button, menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Archiver" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    await waitFor(() => expect(document.activeElement).toBe(button));
    expect(button).toHaveAttribute("aria-describedby", alert.id);
  });

  it("tâche prioritaire : mettre puis retirer (POST puis DELETE /recordings/:id/up_next), le focus revient au ···", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    let { button: button, menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre dans les tâches prioritaires" }));
    await announcement("Tâche mise dans les tâches prioritaires.");
    expect(calls.find((a) => a.url.endsWith("/recordings/101/up_next"))).toMatchObject({ method: "POST", hub: "3" });
    await waitFor(() => expect(document.activeElement).toBe(button));
    ({ button: button, menu } = await openMenu());
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Retirer des tâches prioritaires" }));
    await announcement("Tâche retirée des tâches prioritaires.");
    expect(calls.filter((a) => a.url.endsWith("/recordings/101/up_next")).map((a) => a.method)).toEqual(["POST", "DELETE"]);
    await waitFor(() => expect(document.activeElement).toBe(button));
    ({ menu } = await openMenu());
    expect(within(menu).getByRole("menuitem", { name: "Mettre dans les tâches prioritaires" })).toBeInTheDocument();
  });

  it("tâche prioritaire absente d'une tâche cochée, d'une série ou en lecture seule (l'API ne l'offre pas)", async () => {
    stub({ ...DATA, todo: { ...DATA.todo, up_next: null } });
    renderPage("/projects/7/todos/101");
    const { menu } = await openMenu();
    expect(within(menu).getByRole("menuitem", { name: "Déplacer" })).toBeInTheDocument();
    expect(within(menu).queryByRole("menuitem", { name: /tâches prioritaires/ })).toBeNull();
  });

  it("ranger sous une tâche : liste cherchable des voisines, choix exigé, POST /todos/:id/nest, le focus revient au titre", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    const { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Ranger sous une tâche…" }));
    const form = screen.getByTestId("todo-nest-form");
    const field = within(form).getByRole("combobox", { name: "Ranger sous" });
    await waitFor(() => expect(document.activeElement).toBe(field));
    // Sans choix : refus attaché au champ, focus au champ, rien d'envoyé.
    fireEvent.click(within(form).getByRole("button", { name: "Ranger" }));
    const alert = await within(form).findByRole("alert");
    expect(alert).toHaveTextContent("Choisis une tâche.");
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field.getAttribute("aria-describedby")).toContain(alert.id);
    expect(document.activeElement).toBe(field);
    expect(calls.some((a) => a.url.endsWith("/nest"))).toBe(false);
    // La liste se cherche : « essences » ne garde qu'une voisine.
    fireEvent.change(field, { target: { value: "essences" } });
    expect(screen.queryByRole("option", { name: "Préparer le sol" })).toBeNull();
    fireEvent.click(screen.getByRole("option", { name: "Choisir les essences" }));
    fireEvent.click(within(form).getByRole("button", { name: "Ranger" }));
    await announcement("« Commander les plants » est rangée sous « Choisir les essences ».");
    expect(calls.find((a) => a.url.endsWith("/todos/101/nest"))).toMatchObject({ method: "POST", hub: "3", body: { host_id: 103 } });
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Commander les plants" })).toBe(document.activeElement));
    const open = await openMenu();
    expect(within(open.menu).queryByRole("menuitem", { name: "Ranger sous une tâche…" })).toBeNull();
    expect(screen.getByRole("link", { name: "Choisir les essences" })).toHaveAttribute("href", "/projects/7/todos/103");
  });

  it("ranger sous une tâche : refus du modèle dit sur le champ ; geste absent sans voisine possible", async () => {
    stub(DATA, { refusal: { status: 422, code: "nest_refused" } });
    renderPage("/projects/7/todos/101");
    let { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Ranger sous une tâche…" }));
    const form = screen.getByTestId("todo-nest-form");
    const field = within(form).getByRole("combobox", { name: "Ranger sous" });
    fireEvent.click(field);
    fireEvent.click(screen.getByRole("option", { name: "Préparer le sol" }));
    fireEvent.click(within(form).getByRole("button", { name: "Ranger" }));
    const alert = await within(form).findByRole("alert");
    expect(alert).toHaveTextContent("La tâche n'a pas pu être rangée.");
    expect(field).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(document.activeElement).toBe(field));
    cleanup();
    stub({ ...DATA, todo: { ...DATA.todo, nest_hosts: [] } });
    renderPage("/projects/7/todos/101");
    ({ menu } = await openMenu());
    expect(within(menu).queryByRole("menuitem", { name: "Ranger sous une tâche…" })).toBeNull();
  });

  it("ouverte depuis Academy › Tâches (?from=academy) : le fil, la liste, la sous-tâche et la corbeille gardent l'origine", async () => {
    const calls = stub({ ...DATA, parent_todo: { id: 90, title: "Préparer le terrain" } });
    const router = renderPage("/projects/7/todos/101?from=academy");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy › Tâches" })).toHaveAttribute("href", "/academy/tasks");
    expect(within(ariane).getByRole("link", { name: "Plantation" })).toHaveAttribute("href", "/projects/7/todolists/71?from=academy");
    expect(screen.getByRole("link", { name: "Préparer le terrain" })).toHaveAttribute("href", "/projects/7/todos/90?from=academy");
    const { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre à la corbeille" }));
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/tasks"));
    expect(calls.some((a) => a.method === "DELETE")).toBe(true);
  });

  it("une valeur de `depuis` autre que « academy » est ignorée : le fil reste celui du projet", async () => {
    stub();
    renderPage("/projects/7/todos/101?from=//exemple.org");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: /Tâches/ })).toHaveAttribute("href", "/projects/7/tasks");
    expect(within(ariane).getByRole("link", { name: "Plantation" })).toHaveAttribute("href", "/projects/7/todolists/71");
  });

  it("en lecture seule : aucun geste d'écriture", async () => {
    stub({ ...DATA, project: { ...DATA.project, writable: false }, people: [], todo: { ...DATA.todo, up_next: null, nest_hosts: [] } });
    renderPage("/projects/7/todos/101");
    const title = await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByText("Tâche à faire")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Plus d'actions" })).toBeNull();
    for (const name of ["Modifier le libellé", "Déplacer", "Mettre à la corbeille", "Suivre cette tâche", "Ajouter", "Archiver", "Restaurer", "Ranger sous une tâche…", /tâches prioritaires/]) {
      expect(screen.queryByRole("button", { name: name })).toBeNull();
    }
    expect(screen.queryByLabelText("Nouvelle sous-tâche")).toBeNull();
    fireEvent.doubleClick(title);
    expect(screen.queryByLabelText("Titre de la tâche")).toBeNull();
  });

  it("une série ne se coche pas : elle montre sa règle", async () => {
    stub({ ...DATA, todo: { ...DATA.todo, recurrence: { role: "series", label: "Chaque lundi", series: null, instances: [] } } });
    renderPage("/projects/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.queryByRole("button", { name: "Marquer comme accomplie" })).toBeNull();
    expect(screen.getAllByText("Chaque lundi").length).toBeGreaterThan(0);
    expect(document.body.textContent).not.toContain("dans l'ancienne version.");
  });

  it("changer la règle de répétition : le choix et la date de fin partent dans PATCH /todos/:id, annoncés, le focus revient au bouton", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    expect(await screen.findByTestId("todo-repeat-current")).toHaveTextContent("Ne se répète pas");
    fireEvent.click(screen.getByRole("button", { name: "Répéter cette tâche" }));
    const rule = screen.getByLabelText("Répéter");
    await waitFor(() => expect(rule).toHaveFocus());
    expect(within(rule).getAllByRole("option").map((o) => o.textContent)).toEqual(["Ne pas répéter", "Tous les jours", "Toutes les semaines"]);
    expect(screen.queryByLabelText("Jusqu'au (facultatif)")).toBeNull();
    fireEvent.change(rule, { target: { value: "weekly" } });
    fireEvent.change(screen.getByLabelText("Jusqu'au (facultatif)"), { target: { value: "2027-06-30" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await announcement("Répétition : toutes les semaines, jusqu'au mercredi 30 juin.");
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({ recurrence: "weekly", recurrence_until: "2027-06-30" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Répéter cette tâche" })).toHaveFocus());
  });

  it("arrêter la série : « Ne pas répéter » part avec une fin vide ; Échap annule sans écrire", async () => {
    const calls = stub({
      ...DATA,
      todo: {
        ...DATA.todo,
        recurrence: { role: "series", label: "Toutes les semaines", series: null, instances: [] },
        repeat: { rule: "weekly", until: "2027-06-30", options: OPTIONS },
      },
    });
    renderPage("/projects/7/todos/101");
    expect(await screen.findByTestId("todo-repeat-current")).toHaveTextContent("Toutes les semaines, jusqu'au mercredi 30 juin");
    fireEvent.click(screen.getByRole("button", { name: /Modifier la répétition/ }));
    const rule = screen.getByLabelText("Répéter");
    expect(rule).toHaveValue("weekly");
    fireEvent.keyDown(rule, { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: /Modifier la répétition/ })).toHaveFocus());
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: /Modifier la répétition/ }));
    fireEvent.change(screen.getByLabelText("Répéter"), { target: { value: "none" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await announcement("La tâche ne se répète plus.");
    expect(calls.find((a) => a.method === "PATCH")!.body).toEqual({ recurrence: "none", recurrence_until: "" });
  });

  it("Échap ferme aussi le formulaire de répétition depuis le champ « Jusqu'au »", async () => {
    const calls = stub();
    renderPage("/projects/7/todos/101");
    await screen.findByTestId("todo-repeat-current");
    fireEvent.click(screen.getByRole("button", { name: "Répéter cette tâche" }));
    fireEvent.change(screen.getByLabelText("Répéter"), { target: { value: "weekly" } });
    fireEvent.keyDown(screen.getByLabelText("Jusqu'au (facultatif)"), { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Répéter cette tâche" })).toHaveFocus());
    expect(screen.queryByLabelText("Répéter")).toBeNull();
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("des notes qui ne portent qu'un fichier s'enregistrent telles quelles : jamais envoyées vides", async () => {
    const record = '<action-text-attachment sgid="sgid-piece-1" content-type="application/pdf" filename="devis.pdf"></action-text-attachment>';
    const calls = stub({ ...DATA, todo: { ...DATA.todo, notes_source_html: record } });
    renderPage("/projects/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier les notes" }));
    await screen.findByLabelText("Notes de la tâche", { selector: "[contenteditable]" }).catch(() => undefined);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH")).toBe(true));
    const notes = (calls.find((a) => a.method === "PATCH")!.body as { notes: string }).notes;
    expect(notes).not.toBe("");
    expect(notes).toContain("action-text-attachment");
    expect(notes).toContain("sgid-piece-1");
  });

  it("sans échéance, sur une occurrence ou en lecture seule : pas de formulaire de répétition ; plus de renvoi vers l'ancienne version pour la règle", async () => {
    stub({ ...DATA, todo: { ...DATA.todo, repeat: null } });
    renderPage("/projects/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.queryByRole("button", { name: "Répéter cette tâche" })).toBeNull();
    expect(screen.queryByTestId("todo-repeat-current")).toBeNull();
  });

  it("des notes avec fichiers se reprennent dans l'éditeur par leur source ; un corps que l'éditeur ne garde pas reste tel quel, sans renvoi v1", async () => {
    stub({ ...DATA, todo: { ...DATA.todo, notes_editable: false, notes_source_html: null } });
    renderPage("/projects/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByText(/elles restent telles quelles/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Modifier les notes" })).toBeNull();
    expect(document.body.textContent).not.toContain("elles se modifient dans");
  });

  it("une tâche introuvable le dit et renvoie aux tâches du projet", async () => {
    stub(404);
    renderPage("/projects/7/todos/999");
    await screen.findByRole("heading", { level: 1, name: "Tâche introuvable" });
    expect(screen.getByRole("link", { name: "Voir les tâches du projet" })).toHaveAttribute("href", "/projects/7/tasks");
    expect(screen.getByRole("link", { name: "la corbeille du projet" })).toHaveAttribute("href", "/projects/7/trash");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });

  it("un refus d'écriture est dit en clair", async () => {
    stub(DATA, { refusal: { status: 403, code: "read_only_project" } });
    renderPage("/projects/7/todos/101");
    fireEvent.click(await screen.findByRole("button", { name: "Marquer comme accomplie" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
  });
});
