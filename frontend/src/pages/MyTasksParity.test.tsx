import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Entrusted, Open, Task, Finished } from "../api/myTasks";

// La parité de « Mes tâches » avec la v1 avant sa redirection : pastilles des assignés, « Voir le message »,
// réouverture d'un rappel terminé, table et colonne d'une carte, groupement projet puis liste avec le pôle,
// et tout ce que « Assignées par moi » annonce (périmètre, total, compte par personne, date d'achèvement).

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const HUBS = [{ id: 1, name: "Semisto Wallonie" }];

const MANGO = { key: "nursery", label: "Nursery", color: "#ef9b0d", ink: "#8a5700" };
const task = (id: number, title: string, extra: Partial<Task> = {}): Task => ({
  id, title, type: "Todo", due_on: null, project: "Pépinière", project_id: 5, hub_id: 1, list: "Semis", priority: false, completable: true,
  assignees: [], card: false, column: null, pole: MANGO, location: { id: 70, title: "Semis", url: "/projects/5/todolists/70" }, link: `/projects/5/todos/${id}`, ...extra,
});

const OPEN: Open = {
  date: "2026-12-01",
  hubs: HUBS,
  tasks: [
    task(11, "Commander les greffons", { assignees: [{ id: 1, name: "Léa Martin", short: "Léa" }, { id: 2, name: "Julie Collin", short: "Julie" }] }),
    task(12, "Répondre au devis", { project: "Verger nord", project_id: 6, list: "Devis", location: { id: 71, title: "Devis", url: "/projects/6/todolists/71" }, pole: null, priority: true }),
    task(13, "Fiche du pommier", { type: "Card", completable: false, card: true, column: "À faire", list: null, location: { id: 80, title: "Fiches", url: "/projects/5/card-tables/80" }, link: "/projects/5/cards/13" }),
  ],
  reminders: [
    { id: 3, title: "Relire le message de Julie", due_on: null, hub_id: 1, completed_at: null, saved_message_id: 9 },
  ],
};

const FINISHED: Finished = {
  hubs: HUBS,
  tasks: [],
  reminders: [{ id: 4, title: "Appeler le pépiniériste", due_on: null, hub_id: 1, completed_at: "2026-11-30T10:00:00Z", saved_message_id: null }],
};

const ENTRUSTED: Entrusted = {
  date: "2026-12-01",
  hubs: HUBS,
  groups: [
    { person: { id: 8, name: "Julie Collin" }, tasks: [task(30, "Tondre la prairie", { due_on: "2026-12-03" }), task(32, "Tailler les haies", { project: "Verger nord", project_id: 6, pole: null })] },
    { person: { id: 9, name: "Hugo Petit" }, tasks: [task(33, "Semer les courges")] },
  ],
  completed: [{ person: { id: 8, name: "Julie Collin" }, tasks: [task(31, "Pailler le verger", { completed_at: "2026-11-30T09:00:00Z" })] }],
};

type Call = { url: string; method: string; headers: Record<string, string>; body: unknown };

function stub({ entrusted = ENTRUSTED, opened: open = OPEN }: { entrusted?: Entrusted; opened?: Open } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, headers: (init.headers ?? {}) as Record<string, string>, body: init.body ? JSON.parse(String(init.body)) : null });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      if (method !== "GET") return json({});
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/account")) return json({ account: { notifications: { weekly_tasks_email_enabled: false } }, choices: {}, timesheet_ratio: null });
      if (url.endsWith("/my/tasks")) return json({ my_tasks: open });
      if (url.endsWith("/my/tasks/completed")) return json({ my_tasks: FINISHED });
      if (url.endsWith("/my/tasks/delegated")) return json({ my_tasks: entrusted });
      return json({}, 404);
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
}

describe("Mes tâches : la parité de la v1", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("chaque ligne porte les pastilles de ses assignés, et le projet a la teinte de son pôle", async () => {
    stub();
    renderPage("/my/tasks?view=all");
    const link = await screen.findByRole("link", { name: "Commander les greffons" });
    expect(link).toHaveAttribute("href", "/projects/5/todos/11");
    const row = link.closest("div.border-t") as HTMLElement;
    const assigned = within(row).getByRole("list", { name: "Assignée à" });
    expect(within(assigned).getAllByRole("listitem").map((li) => li.textContent)).toEqual(["LMLéa", "JCJulie"]);
    const badge = within(row).getByTestId("tache-projet");
    expect(badge).toHaveAttribute("data-pole", "nursery");
    expect(badge).toHaveStyle({ color: "#8a5700" });
  });

  it("une carte n'a pas de case : sa table et sa colonne sont dites, son titre mène à sa page", async () => {
    stub();
    renderPage("/my/tasks?view=all");
    const link = await screen.findByRole("link", { name: "Fiche du pommier" });
    expect(link).toHaveAttribute("href", "/projects/5/cards/13");
    const row = link.closest("div.border-t") as HTMLElement;
    expect(within(row).queryByRole("button", { name: /Marquer « Fiche du pommier »/ })).not.toBeInTheDocument();
    expect(row).toHaveTextContent("Fiches : À faire");
  });

  it("un rappel né d'un message gardé propose « Voir le message » par la porte du hub", async () => {
    stub();
    renderPage("/my/tasks?view=all");
    const see = await screen.findByRole("link", { name: "Voir le message" });
    expect(see).toHaveAttribute("href", "/open/saved_message/9");
    expect(screen.getAllByRole("link", { name: "Voir le message" })).toHaveLength(1);
    expect(see).toHaveClass("min-h-11");
  });

  it("un rappel terminé se rouvre, dans le hub de la ligne, et c'est annoncé", async () => {
    const calls = stub();
    renderPage("/my/tasks?view=completed");
    fireEvent.click(await screen.findByRole("button", { name: "Rouvrir « Appeler le pépiniériste »" }));
    await waitFor(() => expect(calls.some((a) => a.method === "PATCH")).toBe(true));
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/reminders\/4$/);
    expect(patch.body).toEqual({ personal_reminder: { completed: false } });
    expect(patch.headers["X-Hub-Id"]).toBe("1");
    expect(await screen.findByText("« Appeler le pépiniériste » est rouvert.")).toBeInTheDocument();
  });

  it("Terminées : la date d'achèvement est sur la ligne", async () => {
    stub();
    renderPage("/my/tasks?view=completed");
    const row = (await screen.findByText("Appeler le pépiniériste")).closest("div.border-t") as HTMLElement;
    expect(within(row).getByTestId("tache-faite-le")).toHaveTextContent("Faite le 30 nov.");
  });

  it("Par projet : projet (pastille du pôle, lien), puis liste (lien), puis lignes ; les rappels en post-it au-dessus", async () => {
    stub();
    renderPage("/my/tasks?view=all&group=project");
    await screen.findByRole("region", { name: "Le reste de mes tâches" });
    expect(screen.getAllByRole("region").map((r) => r.getAttribute("aria-label"))).toEqual(["Mes rappels", "Tâches prioritaires", "Le reste de mes tâches"]);

    const priority = screen.getByRole("region", { name: "Tâches prioritaires" });
    expect(within(priority).getByRole("link", { name: "Verger nord" })).toHaveAttribute("href", "/open/project/6");
    expect(within(priority).getByRole("link", { name: "Devis" })).toHaveAttribute("href", "/projects/6/todolists/71");

    const remainder = screen.getByRole("region", { name: "Le reste de mes tâches" });
    const project = within(remainder).getByTestId("my-tasks-project-name");
    expect(project).toHaveTextContent("Pépinière");
    expect(project).toHaveAttribute("data-pole", "nursery");
    expect(project).toHaveStyle({ color: "#8a5700" });
    expect(within(remainder).getAllByTestId("my-tasks-sublist").map((h) => h.textContent)).toEqual(["Semis", "Table de cartes : À faire"]);
    expect(within(remainder).getByRole("link", { name: "Semis" })).toHaveAttribute("href", "/projects/5/todolists/70");
    expect(within(remainder).getByRole("link", { name: "Commander les greffons" })).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Mes rappels" })).getByRole("link", { name: "Voir le message" })).toBeInTheDocument();
  });

  it("Par échéance reste le groupement par défaut ; le choix passe par l'adresse", async () => {
    stub();
    renderPage("/my/tasks?view=all");
    expect(await screen.findByRole("button", { name: "Par échéance" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Par équipe ou activité" }));
    expect(await screen.findByRole("region", { name: "Le reste de mes tâches" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Par équipe ou activité" })).toHaveAttribute("aria-pressed", "true");
  });

  it("Assignées par moi : le périmètre annoncé, le total, le compte et l'avatar de chaque personne", async () => {
    stub();
    renderPage("/my/tasks?view=delegated");
    expect(await screen.findByTestId("assigned-scope")).toHaveTextContent("Reste à faire");
    expect(screen.getByTestId("assigned-scope-count")).toHaveTextContent("3");
    const julie = screen.getByRole("region", { name: "Julie Collin" });
    expect(within(julie).getByRole("heading", { level: 2 })).toHaveTextContent("JCJulie Collin, (2)");
    expect(within(screen.getByRole("region", { name: "Hugo Petit" })).getByRole("heading", { level: 2 })).toHaveTextContent("(1)");
    expect(within(julie).getAllByTestId("tache-projet").map((a) => a.getAttribute("data-pole"))).toEqual(["nursery", "default"]);
  });

  it("Assignées par moi : le nom de la personne trouve aussi (tout son groupe), sinon on filtre ses tâches, total et comptes suivent", async () => {
    stub();
    renderPage("/my/tasks?view=delegated&q=julie");
    const julie = await screen.findByRole("region", { name: "Julie Collin" });
    expect(within(julie).getAllByRole("link").map((a) => a.textContent)).toEqual(expect.arrayContaining(["Tondre la prairie", "Tailler les haies"]));
    expect(within(julie).getByRole("heading", { level: 2 })).toHaveTextContent("(2)");
    expect(screen.queryByRole("region", { name: "Hugo Petit" })).not.toBeInTheDocument();
    expect(screen.getByTestId("assigned-scope-count")).toHaveTextContent("2");
    // Le groupe terminé de la même personne reste entier aussi.
    expect(screen.getByRole("region", { name: "Julie Collin, fait" })).toBeInTheDocument();
  });

  it("Assignées par moi : une requête qui n'est pas un nom filtre les tâches de chacun", async () => {
    stub();
    renderPage("/my/tasks?view=delegated&q=courges");
    const hugo = await screen.findByRole("region", { name: "Hugo Petit" });
    expect(within(hugo).getByRole("heading", { level: 2 })).toHaveTextContent("(1)");
    expect(screen.queryByRole("region", { name: "Julie Collin" })).not.toBeInTheDocument();
    expect(screen.getByTestId("assigned-scope-count")).toHaveTextContent("1");
  });

  it("Assignées par moi : une carte garde le nom de sa table, sans deux-points orphelin", async () => {
    const card = (id: number, title: string, column: string | null) =>
      task(id, title, { type: "Card", completable: false, card: true, column: column, list: null, location: { id: 80, title: "Fiches", url: "/projects/5/card-tables/80" }, link: `/projects/5/cards/${id}` });
    stub({ entrusted: { ...ENTRUSTED, groups: [{ person: { id: 8, name: "Julie Collin" }, tasks: [card(40, "Fiche du poirier", "En cours"), card(41, "Fiche du prunier", null)] }], completed: [] } });
    renderPage("/my/tasks?view=delegated");
    const pearTree = (await screen.findByRole("link", { name: "Fiche du poirier" })).closest("div.border-t") as HTMLElement;
    expect(pearTree).toHaveTextContent("Fiches : En cours");
    const plumTree = screen.getByRole("link", { name: "Fiche du prunier" }).closest("div.border-t") as HTMLElement;
    expect(plumTree).toHaveTextContent("Fiches");
    expect(plumTree.textContent).not.toMatch(/Fiches\s*:/);
  });

  it("Par projet : une carte sans colonne a pour sous-liste « Table de cartes », sans deux-points orphelin", async () => {
    const without = task(50, "Fiche du cerisier", { type: "Card", completable: false, card: true, column: null, list: null, location: { id: 80, title: "Fiches", url: "/projects/5/card-tables/80" }, link: "/projects/5/cards/50" });
    stub({ opened: { ...OPEN, tasks: [without], reminders: [] } });
    renderPage("/my/tasks?view=all&group=project");
    await screen.findByRole("link", { name: "Fiche du cerisier" });
    expect(screen.getAllByTestId("my-tasks-sublist").map((h) => h.textContent)).toEqual(["Table de cartes"]);
  });

  it("Assignées par moi : la date d'achèvement des terminées, repliées par défaut, dépliées par `done=1`", async () => {
    stub();
    renderPage("/my/tasks?view=delegated");
    const details = await screen.findByTestId("assigned-completed");
    expect(details).not.toHaveAttribute("open");
    expect(within(details).getByTestId("tache-faite-le")).toHaveTextContent("Faite le 30 nov.");
    cleanup();
    renderPage("/my/tasks?view=delegated&done=1");
    expect(await screen.findByTestId("assigned-completed")).toHaveAttribute("open");
  });

  it("Assignées par moi : l'état vide dit ce qui viendra, et celui des terminées l'est aussi", async () => {
    stub({ entrusted: { ...ENTRUSTED, groups: [], completed: [] } });
    renderPage("/my/tasks?view=delegated");
    const empty = await screen.findByTestId("assigned-blank");
    expect(empty).toHaveTextContent("Rien en attente");
    expect(empty).toHaveTextContent("apparaissent ici tant qu'elles ne sont pas faites");
    expect(screen.queryByTestId("assigned-scope-count")).not.toBeInTheDocument();
    expect(screen.getByTestId("assigned-completed-blank")).toHaveTextContent("Rien de terminé pour l'instant.");
  });
});
