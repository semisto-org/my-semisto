import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Confiees, Ouvertes, Tache, Terminees } from "../api/myTasks";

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

const MANGUE = { key: "nursery", label: "Nursery", color: "#ef9b0d", ink: "#8a5700" };
const tache = (id: number, title: string, extra: Partial<Tache> = {}): Tache => ({
  id, title, type: "Todo", due_on: null, project: "Pépinière", project_id: 5, hub_id: 1, list: "Semis", prioritaire: false, completable: true,
  assignees: [], carte: false, colonne: null, pole: MANGUE, lieu: { id: 70, title: "Semis", url: "/projects/5/todolists/70" }, lien: `/projects/5/todos/${id}`, ...extra,
});

const OUVERTES: Ouvertes = {
  date: "2026-12-01",
  hubs: HUBS,
  taches: [
    tache(11, "Commander les greffons", { assignees: [{ id: 1, name: "Léa Martin", short: "Léa" }, { id: 2, name: "Julie Collin", short: "Julie" }] }),
    tache(12, "Répondre au devis", { project: "Verger nord", project_id: 6, list: "Devis", lieu: { id: 71, title: "Devis", url: "/projects/6/todolists/71" }, pole: null, prioritaire: true }),
    tache(13, "Fiche du pommier", { type: "Card", completable: false, carte: true, colonne: "À faire", list: null, lieu: { id: 80, title: "Fiches", url: "/projects/5/card-tables/80" }, lien: "/projects/5/cards/13" }),
  ],
  rappels: [
    { id: 3, title: "Relire le message de Julie", due_on: null, hub_id: 1, completed_at: null, saved_message_id: 9 },
  ],
};

const TERMINEES: Terminees = {
  hubs: HUBS,
  taches: [],
  rappels: [{ id: 4, title: "Appeler le pépiniériste", due_on: null, hub_id: 1, completed_at: "2026-11-30T10:00:00Z", saved_message_id: null }],
};

const CONFIEES: Confiees = {
  date: "2026-12-01",
  hubs: HUBS,
  groupes: [
    { person: { id: 8, name: "Julie Collin" }, taches: [tache(30, "Tondre la prairie", { due_on: "2026-12-03" }), tache(32, "Tailler les haies", { project: "Verger nord", project_id: 6, pole: null })] },
    { person: { id: 9, name: "Hugo Petit" }, taches: [tache(33, "Semer les courges")] },
  ],
  terminees: [{ person: { id: 8, name: "Julie Collin" }, taches: [tache(31, "Pailler le verger", { completed_at: "2026-11-30T09:00:00Z" })] }],
};

type Appel = { url: string; method: string; headers: Record<string, string>; body: unknown };

function stub({ confiees = CONFIEES, ouvertes = OUVERTES }: { confiees?: Confiees; ouvertes?: Ouvertes } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      appels.push({ url, method, headers: (init.headers ?? {}) as Record<string, string>, body: init.body ? JSON.parse(String(init.body)) : null });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      if (method !== "GET") return json({});
      if (url.endsWith("/me")) return json(ME);
      if (url.endsWith("/account")) return json({ account: { notifications: { weekly_tasks_email_enabled: false } }, choices: {}, timesheet_ratio: null });
      if (url.endsWith("/my/tasks")) return json({ my_tasks: ouvertes });
      if (url.endsWith("/my/tasks/completed")) return json({ my_tasks: TERMINEES });
      if (url.endsWith("/my/tasks/delegated")) return json({ my_tasks: confiees });
      return json({}, 404);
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
}

describe("Mes tâches : la parité de la v1", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("chaque ligne porte les pastilles de ses assignés, et le projet a la teinte de son pôle", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    const lien = await screen.findByRole("link", { name: "Commander les greffons" });
    expect(lien).toHaveAttribute("href", "/projects/5/todos/11");
    const ligne = lien.closest("div.border-t") as HTMLElement;
    const assignes = within(ligne).getByRole("list", { name: "Assignée à" });
    expect(within(assignes).getAllByRole("listitem").map((li) => li.textContent)).toEqual(["LMLéa", "JCJulie"]);
    const pastille = within(ligne).getByTestId("tache-projet");
    expect(pastille).toHaveAttribute("data-pole", "nursery");
    expect(pastille).toHaveStyle({ color: "#8a5700" });
  });

  it("une carte n'a pas de case : sa table et sa colonne sont dites, son titre mène à sa page", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    const lien = await screen.findByRole("link", { name: "Fiche du pommier" });
    expect(lien).toHaveAttribute("href", "/projects/5/cards/13");
    const ligne = lien.closest("div.border-t") as HTMLElement;
    expect(within(ligne).queryByRole("button", { name: /Marquer « Fiche du pommier »/ })).not.toBeInTheDocument();
    expect(ligne).toHaveTextContent("Fiches : À faire");
  });

  it("un rappel né d'un message gardé propose « Voir le message » par la porte du hub", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    const voir = await screen.findByRole("link", { name: "Voir le message" });
    expect(voir).toHaveAttribute("href", "/open/saved_message/9");
    expect(screen.getAllByRole("link", { name: "Voir le message" })).toHaveLength(1);
    expect(voir).toHaveClass("min-h-11");
  });

  it("un rappel terminé se rouvre, dans le hub de la ligne, et c'est annoncé", async () => {
    const appels = stub();
    renderPage("/my/tasks?view=terminees");
    fireEvent.click(await screen.findByRole("button", { name: "Rouvrir « Appeler le pépiniériste »" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toMatch(/\/api\/v1\/my\/reminders\/4$/);
    expect(patch.body).toEqual({ personal_reminder: { completed: false } });
    expect(patch.headers["X-Hub-Id"]).toBe("1");
    expect(await screen.findByText("« Appeler le pépiniériste » est rouvert.")).toBeInTheDocument();
  });

  it("Terminées : la date d'achèvement est sur la ligne", async () => {
    stub();
    renderPage("/my/tasks?view=terminees");
    const ligne = (await screen.findByText("Appeler le pépiniériste")).closest("div.border-t") as HTMLElement;
    expect(within(ligne).getByTestId("tache-faite-le")).toHaveTextContent("Faite le 30 nov.");
  });

  it("Par projet : projet (pastille du pôle, lien), puis liste (lien), puis lignes ; les rappels en post-it au-dessus", async () => {
    stub();
    renderPage("/my/tasks?view=toutes&group=projet");
    await screen.findByRole("region", { name: "Le reste de mes tâches" });
    expect(screen.getAllByRole("region").map((r) => r.getAttribute("aria-label"))).toEqual(["Mes rappels", "Tâches prioritaires", "Le reste de mes tâches"]);

    const prioritaires = screen.getByRole("region", { name: "Tâches prioritaires" });
    expect(within(prioritaires).getByRole("link", { name: "Verger nord" })).toHaveAttribute("href", "/open/project/6");
    expect(within(prioritaires).getByRole("link", { name: "Devis" })).toHaveAttribute("href", "/projects/6/todolists/71");

    const reste = screen.getByRole("region", { name: "Le reste de mes tâches" });
    const projet = within(reste).getByTestId("my-tasks-project-name");
    expect(projet).toHaveTextContent("Pépinière");
    expect(projet).toHaveAttribute("data-pole", "nursery");
    expect(projet).toHaveStyle({ color: "#8a5700" });
    expect(within(reste).getAllByTestId("my-tasks-sublist").map((h) => h.textContent)).toEqual(["Semis", "Table de cartes : À faire"]);
    expect(within(reste).getByRole("link", { name: "Semis" })).toHaveAttribute("href", "/projects/5/todolists/70");
    expect(within(reste).getByRole("link", { name: "Commander les greffons" })).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Mes rappels" })).getByRole("link", { name: "Voir le message" })).toBeInTheDocument();
  });

  it("Par échéance reste le groupement par défaut ; le choix passe par l'adresse", async () => {
    stub();
    renderPage("/my/tasks?view=toutes");
    expect(await screen.findByRole("button", { name: "Par échéance" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Par projet" }));
    expect(await screen.findByRole("region", { name: "Le reste de mes tâches" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Par projet" })).toHaveAttribute("aria-pressed", "true");
  });

  it("Assignées par moi : le périmètre annoncé, le total, le compte et l'avatar de chaque personne", async () => {
    stub();
    renderPage("/my/tasks?view=confiees");
    expect(await screen.findByTestId("assigned-scope")).toHaveTextContent("Reste à faire");
    expect(screen.getByTestId("assigned-scope-count")).toHaveTextContent("3");
    const julie = screen.getByRole("region", { name: "Julie Collin" });
    expect(within(julie).getByRole("heading", { level: 2 })).toHaveTextContent("JCJulie Collin, (2)");
    expect(within(screen.getByRole("region", { name: "Hugo Petit" })).getByRole("heading", { level: 2 })).toHaveTextContent("(1)");
    expect(within(julie).getAllByTestId("tache-projet").map((a) => a.getAttribute("data-pole"))).toEqual(["nursery", "default"]);
  });

  it("Assignées par moi : le nom de la personne trouve aussi (tout son groupe), sinon on filtre ses tâches, total et comptes suivent", async () => {
    stub();
    renderPage("/my/tasks?view=confiees&q=julie");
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
    renderPage("/my/tasks?view=confiees&q=courges");
    const hugo = await screen.findByRole("region", { name: "Hugo Petit" });
    expect(within(hugo).getByRole("heading", { level: 2 })).toHaveTextContent("(1)");
    expect(screen.queryByRole("region", { name: "Julie Collin" })).not.toBeInTheDocument();
    expect(screen.getByTestId("assigned-scope-count")).toHaveTextContent("1");
  });

  it("Assignées par moi : une carte garde le nom de sa table, sans deux-points orphelin", async () => {
    const carte = (id: number, titre: string, colonne: string | null) =>
      tache(id, titre, { type: "Card", completable: false, carte: true, colonne, list: null, lieu: { id: 80, title: "Fiches", url: "/projects/5/card-tables/80" }, lien: `/projects/5/cards/${id}` });
    stub({ confiees: { ...CONFIEES, groupes: [{ person: { id: 8, name: "Julie Collin" }, taches: [carte(40, "Fiche du poirier", "En cours"), carte(41, "Fiche du prunier", null)] }], terminees: [] } });
    renderPage("/my/tasks?view=confiees");
    const poirier = (await screen.findByRole("link", { name: "Fiche du poirier" })).closest("div.border-t") as HTMLElement;
    expect(poirier).toHaveTextContent("Fiches : En cours");
    const prunier = screen.getByRole("link", { name: "Fiche du prunier" }).closest("div.border-t") as HTMLElement;
    expect(prunier).toHaveTextContent("Fiches");
    expect(prunier.textContent).not.toMatch(/Fiches\s*:/);
  });

  it("Par projet : une carte sans colonne a pour sous-liste « Table de cartes », sans deux-points orphelin", async () => {
    const sans = tache(50, "Fiche du cerisier", { type: "Card", completable: false, carte: true, colonne: null, list: null, lieu: { id: 80, title: "Fiches", url: "/projects/5/card-tables/80" }, lien: "/projects/5/cards/50" });
    stub({ ouvertes: { ...OUVERTES, taches: [sans], rappels: [] } });
    renderPage("/my/tasks?view=toutes&group=projet");
    await screen.findByRole("link", { name: "Fiche du cerisier" });
    expect(screen.getAllByTestId("my-tasks-sublist").map((h) => h.textContent)).toEqual(["Table de cartes"]);
  });

  it("Assignées par moi : la date d'achèvement des terminées, repliées par défaut, dépliées par `done=1`", async () => {
    stub();
    renderPage("/my/tasks?view=confiees");
    const details = await screen.findByTestId("assigned-completed");
    expect(details).not.toHaveAttribute("open");
    expect(within(details).getByTestId("tache-faite-le")).toHaveTextContent("Faite le 30 nov.");
    cleanup();
    renderPage("/my/tasks?view=confiees&done=1");
    expect(await screen.findByTestId("assigned-completed")).toHaveAttribute("open");
  });

  it("Assignées par moi : l'état vide dit ce qui viendra, et celui des terminées l'est aussi", async () => {
    stub({ confiees: { ...CONFIEES, groupes: [], terminees: [] } });
    renderPage("/my/tasks?view=confiees");
    const vide = await screen.findByTestId("assigned-blank");
    expect(vide).toHaveTextContent("Rien en attente");
    expect(vide).toHaveTextContent("apparaissent ici tant qu'elles ne sont pas faites");
    expect(screen.queryByTestId("assigned-scope-count")).not.toBeInTheDocument();
    expect(screen.getByTestId("assigned-completed-blank")).toHaveTextContent("Rien de terminé pour l'instant.");
  });
});
