import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectTask, ProjectTasks } from "../../api/projectTodoset";
import type { ProjectTodolist } from "../../api/projectTodolist";

// La section « Tâches » du collectif (hors projet) : les écrans de l'onglet Tâches
// d'un projet, servis par /my/hub_tasks, et le geste qui y range la liste d'un projet.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    active_member: true,
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const task = (id: number, title: string, extra: Partial<ProjectTask> = {}): ProjectTask => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const SECTION: ProjectTasks = {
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
        taches: [task(601, "Trier les outils", { assignees: [{ id: 2, name: "Tom Exemple" }] }), task(602, "Ranger l'établi")],
        groupes: [], terminees: [task(603, "Vider la remorque", { completed: true })],
      },
      {
        id: 700, title: "Fête des semis", description: null, terminee: false,
        taches: [task(701, "Choisir la date"), task(702, "Réserver la salle", { due_on: "2026-12-20" }), task(703, "Prévenir les voisins", { due_on: "2026-12-10" })],
        groupes: [], terminees: [],
      },
    ],
  },
};

const PROJECT_LIST: ProjectTodolist = {
  date: "2026-12-15",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, archived: false, read_only: false, writable: true },
  todoset: { id: 100, title: "Tâches" },
  liste: {
    id: 200, title: "Printemps", description: null, terminee: false, status: "active",
    auteur: { id: 5, name: "Julie Exemple" }, created_at: "2026-11-02T10:00:00Z", description_html: null,
    taches: [task(21, "Tailler les pommiers")], groupes: [], terminees: [],
  },
  fraction: { done: 0, total: 1 },
  commentaires: [], boosts: [], abonnes: [], abonne: false, edit: null,
} as unknown as ProjectTodolist;

const TODO = {
  project: { id: 3, name: "Tâches", hub_id: 1, archived: false, writable: true, collectif: true },
  todoset: { id: 500, title: "Tâches" },
  list: { id: 600, title: "Rangement de la grange" },
  group: null,
  parent_todo: null,
  todo: {
    id: 601, title: "Trier les outils", status: "active", completed: false, completed_at: null, completer: null,
    creator: { id: 1, name: "Léa Martin" }, created_at: "2026-12-01T10:00:00Z", due_on: null,
    notes_html: null, notes_editable: true, notes_source_html: null, assignees: [], completion_watchers: [], recurrence: null,
    repeat: { rule: "none", until: null, options: [{ value: "none", label: "Ne pas répéter" }] }, up_next: { on: false }, nest_hosts: [],
  },
  subtasks: [], comments: [], boosts: [], subscribers: [], subscribed: false, people: [{ id: 1, name: "Léa Martin" }],
};

type Call = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub({ withOther = false }: { withOther?: boolean } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ url, method, body });
      const answer = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return answer(ME);
      if (url.endsWith("/my/hub_tasks/todoset")) return answer({ project_todoset: SECTION });
      if (url.endsWith("/my/hub_tasks/import") && method === "POST") return answer({ item: { id: 200, type: "todolist", title: "Printemps", parent_id: 500 } });
      if (url.endsWith("/my/hub_tasks/todolists/200"))
        return answer({
          project_todolist: {
            ...PROJECT_LIST,
            projet: { ...PROJECT_LIST.projet, id: 3, name: "Tâches", collectif: true },
            todoset: { id: 500, title: "Tâches", personnes: SECTION.todoset!.personnes, autres_listes: withOther ? [{ id: 600, title: "Rangement de la grange" }] : [] },
            liste: { ...PROJECT_LIST.liste, groupes: [{ id: 250, title: "Semis", taches: [task(26, "Semer les fèves")] }] },
          },
        });
      if (url.endsWith("/todolists/200/demote") && method === "POST") return answer({ recording: { id: 200 } });
      if (url.endsWith("/todo_groups/250/promote") && method === "POST") return answer({ recording: { id: 250 } });
      if (url.endsWith("/my/hub_tasks/todolists/600"))
        return answer({
          project_todolist: {
            ...PROJECT_LIST,
            projet: { ...PROJECT_LIST.projet, id: 3, name: "Tâches", collectif: true },
            todoset: { id: 500, title: "Tâches", personnes: SECTION.todoset!.personnes, autres_listes: [] },
            liste: { ...PROJECT_LIST.liste, id: 600, title: "Rangement de la grange", taches: SECTION.todoset!.listes[0]!.taches },
          },
        });
      if (url.match(/\/my\/hub_tasks\/todos\/60[12]$/)) {
        const id = Number(url.slice(-3));
        return answer({ project_todo: { ...TODO, todo: { ...TODO.todo, id, title: id === 601 ? "Trier les outils" : "Ranger l'établi" } } });
      }
      if (url.endsWith("/todosets/500/todolists/reorder") && method === "PATCH") return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/my/projects/7/todolists/200")) return answer({ project_todolist: PROJECT_LIST });
      if (url.match(/\/recordings\/\d+\/gestures$/)) {
        return answer({
          recording_id: 200, writable: true, movable: false, copyable: false, spotlightable: false, spotlighted: false, unspotlightable: false,
          shareable: false, minutes_only: false, public_link: null, destinations: [], events: [], notified: [],
        });
      }
      if (url.match(/\/recordings\/\d+$/) && (method === "PATCH" || method === "DELETE")) return answer({});
      if (url.match(/\/recordings\/\d+\/archive$/)) return answer({});
      if (url.match(/\/todos\/\d+$/) && method === "PATCH") return answer({});
      if (url.match(/\/todolists\/\d+$/) && method === "PATCH") return answer({});
      if (url.endsWith("/my/hub_tasks/todos/601/destinations"))
        return answer({ destinations: { move: [{ project: { id: 3, name: "Tâches", collectif: true }, entries: [{ id: 610, label: "Achats" }] }], copy: [] } });
      if (url.endsWith("/recordings/601/move") && method === "PATCH") return answer({ id: 601 });
      return answer({ error: { code: "not_found" } }, 404);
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

describe("Tâches du collectif", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la section : une carte par liste, qui ouvre la liste sous /tasks, sans modèles ni projet", async () => {
    const calls = stub();
    renderPage("/tasks");
    expect(await screen.findByText(/Tous les membres actifs y ont accès/)).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "Tâches" })).toBeInTheDocument();
    const card = screen.getByRole("link", { name: "Rangement de la grange" });
    expect(card).toHaveAttribute("href", "/tasks/todolists/600");
    // Ce qui reste à faire, l'avancement, les personnes assignées ; les tâches elles-mêmes restent dans la liste.
    expect(within(card).getByLabelText("2 à faire")).toBeInTheDocument();
    expect(within(card).getByText("1 faite sur 3")).toBeInTheDocument();
    expect(within(card).getByRole("img", { name: "Tâches assignées à Tom Exemple" })).toBeInTheDocument();
    expect(screen.queryByRole("checkbox")).toBeNull();
    expect(screen.queryByRole("link", { name: "Utiliser un modèle de liste" })).toBeNull();
    expect(screen.queryByRole("searchbox", { name: "Filtrer les tâches" })).toBeNull();
    expect(screen.queryByRole("navigation", { name: "Onglets du projet" })).toBeNull();
    expect(calls.some((a) => a.url.endsWith("/api/v1/my/hub_tasks/todoset"))).toBe(true);
    // L'entrée de la barre latérale mène à la section.
    expect(screen.getAllByRole("link", { name: "Tâches" }).some((l) => l.getAttribute("href") === "/tasks")).toBe(true);
  });

  it("l'aperçu d'une carte : les deux tâches à l'échéance la plus proche, le retard d'abord", async () => {
    stub();
    renderPage("/tasks");
    const card = await screen.findByRole("link", { name: "Fête des semis" });
    const rows = within(card).getAllByText(/Prévenir les voisins|Réserver la salle|Choisir la date/).map((n) => n.textContent);
    expect(rows).toEqual(["Prévenir les voisins", "Réserver la salle"]);
    expect(within(card).getByText("1 en retard")).toBeInTheDocument();
    expect(within(card).getByText("+ 1 autre")).toBeInTheDocument();
  });

  it("une carte ouvre sa liste en modale ; une tâche s'ouvre dans la même modale, avec le retour et la voisine", async () => {
    stub();
    const router = renderPage("/tasks");
    fireEvent.click(await screen.findByRole("link", { name: "Rangement de la grange" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks/todolists/600"));
    const modal = await screen.findByRole("dialog");
    // Les cartes restent dessous.
    expect(screen.getByRole("link", { name: "Fête des semis", hidden: true })).toBeInTheDocument();
    fireEvent.click(await within(modal).findByRole("link", { name: "Trier les outils" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks/todos/601"));
    const task = await screen.findByRole("dialog");
    expect(within(task).getByRole("link", { name: "Rangement de la grange" })).toHaveAttribute("href", "/tasks/todolists/600");
    expect(within(task).getByText("1 sur 3")).toBeInTheDocument();
    expect(within(task).getByRole("link", { name: "Tâche suivante" })).toHaveAttribute("href", "/tasks/todos/602");
    expect(within(task).queryByRole("link", { name: "Tâche précédente" })).toBeNull();
    fireEvent.click(within(task).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks"));
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("une carte se déplace au clavier depuis sa poignée : l'ordre complet part au serveur", async () => {
    const calls = stub();
    renderPage("/tasks");
    const handle = await screen.findByRole("button", { name: "Déplacer la liste « Fête des semis »" });
    fireEvent.keyDown(handle, { key: "ArrowLeft" });
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todosets/500/todolists/reorder"))?.body).toEqual({ order: [{ id: 700, position: 0 }, { id: 600, position: 1 }] }));
  });

  it("cocher passe par la porte habituelle des recordings", async () => {
    const calls = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.click(await screen.findByRole("checkbox", { name: "Trier les outils" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/recordings/601") && a.method === "PATCH" && a.body?.completed === true)).toBe(true));
  });

  it("la liste d'un projet se déplace vers Tâches, après confirmation, et la page la suit", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/todolists/200");
    fireEvent.click(await screen.findByRole("button", { name: "Déplacer vers Tâches" }));
    expect(screen.getByText(/Elle quitte le projet avec ses groupes, ses tâches et ses commentaires/)).toBeInTheDocument();
    const buttons = screen.getAllByRole("button", { name: "Déplacer vers Tâches" });
    fireEvent.click(buttons[buttons.length - 1]!);
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks/todolists/200"));
    const sending = calls.find((a) => a.url.endsWith("/my/hub_tasks/import"));
    expect(sending?.body).toEqual({ recording_id: 200 });
  });

  it("la poignée d'une tâche ouvre son menu : modifier, déplacer dans une autre liste, archiver, supprimer", async () => {
    stub();
    renderPage("/tasks/todolists/600");
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la tâche Trier les outils" }));
    const menu = screen.getByRole("menu", { name: "Actions de la tâche Trier les outils" });
    expect(within(menu).getAllByRole("menuitem").map((m) => m.textContent)).toEqual(["Modifier", "Déplacer dans une autre liste", "Assigner", "Archiver", "Supprimer"]);
    expect(document.activeElement).toBe(within(menu).getByRole("menuitem", { name: "Modifier" }));
    fireEvent.keyDown(menu, { key: "Escape" });
    expect(screen.queryByRole("menu")).toBeNull();
  });

  it("« Insérer une tâche en tête » n'existe plus", async () => {
    stub();
    renderPage("/tasks/todolists/600");
    await screen.findByRole("link", { name: "Trier les outils" });
    expect(screen.queryByRole("button", { name: /Insérer une tâche en tête/ })).toBeNull();
  });

  it("double clic sur le titre d'une tâche : on le change sur place, Entrée enregistre", async () => {
    const calls = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.doubleClick(await screen.findByRole("link", { name: "Trier les outils" }));
    const field = screen.getByRole("textbox", { name: "Titre de la tâche Trier les outils" });
    expect(document.activeElement).toBe(field);
    fireEvent.change(field, { target: { value: "Trier et affûter les outils" } });
    fireEvent.keyDown(field, { key: "Enter" });
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todos/601") && a.method === "PATCH")?.body).toEqual({ title: "Trier et affûter les outils" }));
  });

  it("« Modifier » du menu met le titre en édition ; « Supprimer » demande confirmation puis met à la corbeille", async () => {
    const calls = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la tâche Trier les outils" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier" }));
    const field = screen.getByRole("textbox", { name: "Titre de la tâche Trier les outils" });
    fireEvent.keyDown(field, { key: "Escape" });
    fireEvent.click(screen.getByRole("button", { name: "Actions de la tâche Trier les outils" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    const group = screen.getByRole("group", { name: /Supprimer la tâche « Trier les outils »/ });
    fireEvent.click(within(group).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/recordings/601") && a.method === "DELETE")).toBe(true));
  });

  it("« Déplacer dans une autre liste » : les listes se cherchent, puis la tâche part", async () => {
    const calls = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la tâche Trier les outils" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Déplacer dans une autre liste" }));
    const form = await screen.findByRole("form", { name: "Déplacer « Trier les outils » dans une autre liste" });
    const field = await within(form).findByRole("combobox");
    fireEvent.focus(field);
    fireEvent.change(field, { target: { value: "Ach" } });
    fireEvent.click(await within(form).findByRole("option", { name: "Achats" }));
    fireEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/recordings/601/move"))?.body).toEqual({ destination_parent_id: 610 }));
  });

  it("la page d'une liste : « Suivre cette liste » est avec les commentaires, plus de « Clore »", async () => {
    stub();
    renderPage("/tasks/todolists/200");
    const thread = await screen.findByRole("region", { name: "Commentaires" });
    expect(within(thread).getByRole("button", { name: "Suivre cette liste" })).toBeInTheDocument();
    expect(within(thread).getByRole("button", { name: "Que veut dire suivre cette liste ?" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Clore les commentaires" })).toBeNull();
    expect(await screen.findByRole("button", { name: "Signet" })).toHaveAttribute("aria-pressed", "false");
  });

  it("la page d'une liste : copier le lien en icône, l'historique dans le menu", async () => {
    stub();
    renderPage("/tasks/todolists/200");
    expect(await screen.findByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
    const menu = screen.getByRole("button", { name: "Actions de la liste Printemps" });
    fireEvent.click(menu);
    expect(screen.getAllByRole("menuitem").map((m) => m.textContent)).toEqual(["Ajouter un groupe", "Archiver", "Historique des modifications", "Supprimer"]);
    fireEvent.click(screen.getByRole("menuitem", { name: "Historique des modifications" }));
    const panel = await screen.findByRole("region", { name: "Historique des modifications" });
    fireEvent.click(within(panel).getByRole("button", { name: "Fermer l'historique" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Actions de la liste Printemps" })));
    expect(screen.getAllByRole("button", { name: "Copier le lien" })).toHaveLength(1);
    expect(screen.queryByRole("button", { name: "Déplacer vers un autre projet" })).toBeNull();
  });

  it("la page d'une liste : ses groupes ont un menu, la liste devient un groupe d'une autre liste", async () => {
    const calls = stub({ withOther: true });
    renderPage("/tasks/todolists/200");
    fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
    expect(screen.getAllByRole("menuitem").map((m) => m.textContent)).toEqual(["Renommer le groupe", "Transformer en liste", "Archiver le groupe"]);
    fireEvent.keyDown(screen.getByRole("menu", { name: "Actions du groupe Semis" }), { key: "Escape" });
    // Assigner depuis la ligne, dans la section : les membres actifs sont proposés.
    expect(screen.getByRole("button", { name: "Assigner « Tailler les pommiers »" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Transformer en groupe d'une autre liste" }));
    const form = screen.getByRole("form", { name: "Transformer la liste « Printemps » en groupe d'une autre liste" });
    const field = within(form).getByRole("combobox", { name: "Devenir un groupe de la liste" });
    fireEvent.focus(field);
    fireEvent.change(field, { target: { value: "grange" } });
    fireEvent.click(await screen.findByRole("option", { name: "Rangement de la grange" }));
    fireEvent.click(within(form).getByRole("button", { name: "Transformer en groupe" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todolists/200/demote"))?.body).toEqual({ target_todolist_id: 600 }));
    expect(await screen.findByRole("heading", { level: 1, name: "Rangement de la grange" })).toBeInTheDocument();
  });
});
