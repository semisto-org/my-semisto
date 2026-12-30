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
    active_member: true,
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
        taches: [tache(601, "Trier les outils", { assignees: [{ id: 2, name: "Tom Exemple" }] }), tache(602, "Ranger l'établi")],
        groupes: [], terminees: [tache(603, "Vider la remorque", { completed: true })],
      },
      {
        id: 700, title: "Fête des semis", description: null, terminee: false,
        taches: [tache(701, "Choisir la date"), tache(702, "Réserver la salle", { due_on: "2026-12-20" }), tache(703, "Prévenir les voisins", { due_on: "2026-12-10" })],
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

type Appel = { url: string; method: string; body: Record<string, unknown> | undefined };

function stub({ avecAutres = false }: { avecAutres?: boolean } = {}) {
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
        return repondre({
          project_todolist: {
            ...LISTE_PROJET,
            projet: { ...LISTE_PROJET.projet, id: 3, name: "Tâches", collectif: true },
            todoset: { id: 500, title: "Tâches", personnes: SECTION.todoset!.personnes, autres_listes: avecAutres ? [{ id: 600, title: "Rangement de la grange" }] : [] },
            liste: { ...LISTE_PROJET.liste, groupes: [{ id: 250, title: "Semis", taches: [tache(26, "Semer les fèves")] }] },
          },
        });
      if (url.endsWith("/todolists/200/demote") && method === "POST") return repondre({ recording: { id: 200 } });
      if (url.endsWith("/todo_groups/250/promote") && method === "POST") return repondre({ recording: { id: 250 } });
      if (url.endsWith("/my/hub_tasks/todolists/600"))
        return repondre({
          project_todolist: {
            ...LISTE_PROJET,
            projet: { ...LISTE_PROJET.projet, id: 3, name: "Tâches", collectif: true },
            todoset: { id: 500, title: "Tâches", personnes: SECTION.todoset!.personnes, autres_listes: [] },
            liste: { ...LISTE_PROJET.liste, id: 600, title: "Rangement de la grange", taches: SECTION.todoset!.listes[0]!.taches },
          },
        });
      if (url.match(/\/my\/hub_tasks\/todos\/60[12]$/)) {
        const id = Number(url.slice(-3));
        return repondre({ project_todo: { ...TODO, todo: { ...TODO.todo, id, title: id === 601 ? "Trier les outils" : "Ranger l'établi" } } });
      }
      if (url.endsWith("/todosets/500/todolists/reorder") && method === "PATCH") return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/my/projects/7/todolists/200")) return repondre({ project_todolist: LISTE_PROJET });
      if (url.match(/\/recordings\/\d+\/gestures$/)) {
        return repondre({
          recording_id: 200, writable: true, movable: false, copyable: false, spotlightable: false, spotlighted: false, unspotlightable: false,
          shareable: false, minutes_only: false, public_link: null, destinations: [], events: [], notified: [],
        });
      }
      if (url.match(/\/recordings\/\d+$/) && (method === "PATCH" || method === "DELETE")) return repondre({});
      if (url.match(/\/recordings\/\d+\/archive$/)) return repondre({});
      if (url.match(/\/todos\/\d+$/) && method === "PATCH") return repondre({});
      if (url.match(/\/todolists\/\d+$/) && method === "PATCH") return repondre({});
      if (url.endsWith("/my/hub_tasks/todos/601/destinations"))
        return repondre({ destinations: { move: [{ project: { id: 3, name: "Tâches", collectif: true }, entries: [{ id: 610, label: "Achats" }] }], copy: [] } });
      if (url.endsWith("/recordings/601/move") && method === "PATCH") return repondre({ id: 601 });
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

  it("la section : une carte par liste, qui ouvre la liste sous /tasks, sans modèles ni projet", async () => {
    const appels = stub();
    renderPage("/tasks");
    expect(await screen.findByText(/Tous les membres actifs y ont accès/)).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "Tâches" })).toBeInTheDocument();
    const carte = screen.getByRole("link", { name: "Rangement de la grange" });
    expect(carte).toHaveAttribute("href", "/tasks/todolists/600");
    // Ce qui reste à faire, l'avancement, les personnes assignées ; les tâches elles-mêmes restent dans la liste.
    expect(within(carte).getByLabelText("2 à faire")).toBeInTheDocument();
    expect(within(carte).getByText("1 faite sur 3")).toBeInTheDocument();
    expect(within(carte).getByRole("img", { name: "Tâches assignées à Tom Exemple" })).toBeInTheDocument();
    expect(screen.queryByRole("checkbox")).toBeNull();
    expect(screen.queryByRole("link", { name: "Utiliser un modèle de liste" })).toBeNull();
    expect(screen.queryByRole("searchbox", { name: "Filtrer les tâches" })).toBeNull();
    expect(screen.queryByRole("navigation", { name: "Onglets du projet" })).toBeNull();
    expect(appels.some((a) => a.url.endsWith("/api/v1/my/hub_tasks/todoset"))).toBe(true);
    // L'entrée de la barre latérale mène à la section.
    expect(screen.getAllByRole("link", { name: "Tâches" }).some((l) => l.getAttribute("href") === "/tasks")).toBe(true);
  });

  it("l'aperçu d'une carte : les deux tâches à l'échéance la plus proche, le retard d'abord", async () => {
    stub();
    renderPage("/tasks");
    const carte = await screen.findByRole("link", { name: "Fête des semis" });
    const lignes = within(carte).getAllByText(/Prévenir les voisins|Réserver la salle|Choisir la date/).map((n) => n.textContent);
    expect(lignes).toEqual(["Prévenir les voisins", "Réserver la salle"]);
    expect(within(carte).getByText("1 en retard")).toBeInTheDocument();
    expect(within(carte).getByText("+ 1 autre")).toBeInTheDocument();
  });

  it("une carte ouvre sa liste en modale ; une tâche s'ouvre dans la même modale, avec le retour et la voisine", async () => {
    stub();
    const router = renderPage("/tasks");
    fireEvent.click(await screen.findByRole("link", { name: "Rangement de la grange" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks/todolists/600"));
    const modale = await screen.findByRole("dialog");
    // Les cartes restent dessous.
    expect(screen.getByRole("link", { name: "Fête des semis", hidden: true })).toBeInTheDocument();
    fireEvent.click(await within(modale).findByRole("link", { name: "Trier les outils" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks/todos/601"));
    const tache = await screen.findByRole("dialog");
    expect(within(tache).getByRole("link", { name: "Rangement de la grange" })).toHaveAttribute("href", "/tasks/todolists/600");
    expect(within(tache).getByText("1 sur 3")).toBeInTheDocument();
    expect(within(tache).getByRole("link", { name: "Tâche suivante" })).toHaveAttribute("href", "/tasks/todos/602");
    expect(within(tache).queryByRole("link", { name: "Tâche précédente" })).toBeNull();
    fireEvent.click(within(tache).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks"));
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("une carte se déplace au clavier depuis sa poignée : l'ordre complet part au serveur", async () => {
    const appels = stub();
    renderPage("/tasks");
    const poignee = await screen.findByRole("button", { name: "Déplacer la liste « Fête des semis »" });
    fireEvent.keyDown(poignee, { key: "ArrowLeft" });
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todosets/500/todolists/reorder"))?.body).toEqual({ order: [{ id: 700, position: 0 }, { id: 600, position: 1 }] }));
  });

  it("cocher passe par la porte habituelle des recordings", async () => {
    const appels = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.click(await screen.findByRole("checkbox", { name: "Trier les outils" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/601") && a.method === "PATCH" && a.body?.completed === true)).toBe(true));
  });

  it("la liste d'un projet se déplace vers Tâches, après confirmation, et la page la suit", async () => {
    const appels = stub();
    const router = renderPage("/projects/7/todolists/200");
    fireEvent.click(await screen.findByRole("button", { name: "Déplacer vers Tâches" }));
    expect(screen.getByText(/Elle quitte le projet avec ses groupes, ses tâches et ses commentaires/)).toBeInTheDocument();
    const boutons = screen.getAllByRole("button", { name: "Déplacer vers Tâches" });
    fireEvent.click(boutons[boutons.length - 1]!);
    await waitFor(() => expect(router.state.location.pathname).toBe("/tasks/todolists/200"));
    const envoi = appels.find((a) => a.url.endsWith("/my/hub_tasks/import"));
    expect(envoi?.body).toEqual({ recording_id: 200 });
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
    const appels = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.doubleClick(await screen.findByRole("link", { name: "Trier les outils" }));
    const champ = screen.getByRole("textbox", { name: "Titre de la tâche Trier les outils" });
    expect(document.activeElement).toBe(champ);
    fireEvent.change(champ, { target: { value: "Trier et affûter les outils" } });
    fireEvent.keyDown(champ, { key: "Enter" });
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todos/601") && a.method === "PATCH")?.body).toEqual({ title: "Trier et affûter les outils" }));
  });

  it("« Modifier » du menu met le titre en édition ; « Supprimer » demande confirmation puis met à la corbeille", async () => {
    const appels = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la tâche Trier les outils" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier" }));
    const champ = screen.getByRole("textbox", { name: "Titre de la tâche Trier les outils" });
    fireEvent.keyDown(champ, { key: "Escape" });
    fireEvent.click(screen.getByRole("button", { name: "Actions de la tâche Trier les outils" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    const groupe = screen.getByRole("group", { name: /Supprimer la tâche « Trier les outils »/ });
    fireEvent.click(within(groupe).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/601") && a.method === "DELETE")).toBe(true));
  });

  it("« Déplacer dans une autre liste » : les listes se cherchent, puis la tâche part", async () => {
    const appels = stub();
    renderPage("/tasks/todolists/600");
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la tâche Trier les outils" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Déplacer dans une autre liste" }));
    const formulaire = await screen.findByRole("form", { name: "Déplacer « Trier les outils » dans une autre liste" });
    const champ = await within(formulaire).findByRole("combobox");
    fireEvent.focus(champ);
    fireEvent.change(champ, { target: { value: "Ach" } });
    fireEvent.click(await within(formulaire).findByRole("option", { name: "Achats" }));
    fireEvent.click(within(formulaire).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/601/move"))?.body).toEqual({ destination_parent_id: 610 }));
  });

  it("la page d'une liste : « Suivre cette liste » est avec les commentaires, plus de « Clore »", async () => {
    stub();
    renderPage("/tasks/todolists/200");
    const fil = await screen.findByRole("region", { name: "Commentaires" });
    expect(within(fil).getByRole("button", { name: "Suivre cette liste" })).toBeInTheDocument();
    expect(within(fil).getByRole("button", { name: "Que veut dire suivre cette liste ?" })).toBeInTheDocument();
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
    const panneau = await screen.findByRole("region", { name: "Historique des modifications" });
    fireEvent.click(within(panneau).getByRole("button", { name: "Fermer l'historique" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Actions de la liste Printemps" })));
    expect(screen.getAllByRole("button", { name: "Copier le lien" })).toHaveLength(1);
    expect(screen.queryByRole("button", { name: "Déplacer vers un autre projet" })).toBeNull();
  });

  it("la page d'une liste : ses groupes ont un menu, la liste devient un groupe d'une autre liste", async () => {
    const appels = stub({ avecAutres: true });
    renderPage("/tasks/todolists/200");
    fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
    expect(screen.getAllByRole("menuitem").map((m) => m.textContent)).toEqual(["Renommer le groupe", "Transformer en liste", "Archiver le groupe"]);
    fireEvent.keyDown(screen.getByRole("menu", { name: "Actions du groupe Semis" }), { key: "Escape" });
    // Assigner depuis la ligne, dans la section : les membres actifs sont proposés.
    expect(screen.getByRole("button", { name: "Assigner « Tailler les pommiers »" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Transformer en groupe d'une autre liste" }));
    const formulaire = screen.getByRole("form", { name: "Transformer la liste « Printemps » en groupe d'une autre liste" });
    const champ = within(formulaire).getByRole("combobox", { name: "Devenir un groupe de la liste" });
    fireEvent.focus(champ);
    fireEvent.change(champ, { target: { value: "grange" } });
    fireEvent.click(await screen.findByRole("option", { name: "Rangement de la grange" }));
    fireEvent.click(within(formulaire).getByRole("button", { name: "Transformer en groupe" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todolists/200/demote"))?.body).toEqual({ target_todolist_id: 600 }));
    expect(await screen.findByRole("heading", { level: 1, name: "Rangement de la grange" })).toBeInTheDocument();
  });
});
