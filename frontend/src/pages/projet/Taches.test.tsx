import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TacheProjet, TachesDuProjet } from "../../api/projectTodoset";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tache = (id: number, title: string, extra: Partial<TacheProjet> = {}): TacheProjet => ({
  id, title, completed: false, due_on: null, completable: true, recurrente: false,
  assignees: [], sous_taches: null, commentaires: 0, ...extra,
});

const BASE: TachesDuProjet = {
  date: "2026-12-01",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false, outils: { messages: 70, documents: 71 } },
  todoset: {
    id: 100,
    title: "Tâches",
    libres: { list_id: 101, taches: [tache(11, "Arroser les semis")], terminees: [] },
    listes: [
      {
        id: 200, title: "Printemps", description: "Avant la reprise de végétation.", terminee: false,
        taches: [
          tache(21, "Tailler les pommiers", { due_on: "2026-11-28", assignees: [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Exemple" }, { id: 8, name: "Zoé Exemple" }], sous_taches: { total: 3, done: 1 } }),
          tache(22, "Pailler les buttes", { due_on: "2026-12-10" }),
          tache(23, "Commander les plants"),
        ],
        groupes: [{ id: 210, title: "Semis", taches: [tache(24, "Semer les fèves")] }],
        terminees: [tache(25, "Nettoyer les outils", { completed: true })],
      },
      {
        id: 300, title: "Hiver", description: null, terminee: true,
        taches: [], groupes: [], terminees: [tache(31, "Protéger les jeunes plants", { completed: true })],
      },
    ],
  },
};

type Appel = { url: string; method: string; hub: string | null; body: unknown };

function stub(options: { donnees?: TachesDuProjet; statut?: number; echecEcriture?: boolean } = {}) {
  const appels: Appel[] = [];
  // Une copie : cocher change l'état du « serveur », jamais celui des autres tests.
  const etat = structuredClone(options.donnees ?? BASE);
  let statut = options.statut ?? 200;
  const toutes = () => {
    const t = etat.todoset!;
    return [t.libres, ...t.listes, ...t.listes.flatMap((l) => l.groupes)];
  };
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body });
      const repondre = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return repondre(ME);
      if (method !== "GET" && options.echecEcriture) return repondre({ error: { code: "read_only_project" } }, 403);
      const coche = url.match(/\/recordings\/(\d+)$/);
      if (coche && method === "PATCH") {
        const id = Number(coche[1]);
        for (const bloc of toutes()) {
          const terminees = "terminees" in bloc ? bloc.terminees : [];
          const i = bloc.taches.findIndex((t) => t.id === id);
          if (i >= 0 && body.completed) terminees.push({ ...bloc.taches.splice(i, 1)[0]!, completed: true });
          const j = terminees.findIndex((t) => t.id === id);
          if (j >= 0 && !body.completed) bloc.taches.push({ ...terminees.splice(j, 1)[0]!, completed: false });
        }
        return repondre({});
      }
      const ajout = url.match(/\/todolists\/(\d+)\/todos$/);
      if (ajout) {
        const bloc = toutes().find((b) => "id" in b && b.id === Number(ajout[1]));
        bloc?.taches.push(tache(900 + appels.length, body.title));
        return repondre({}, 201);
      }
      if (url.match(/\/todosets\/\d+\/todos$/)) {
        etat.todoset!.libres.taches.push(tache(950 + appels.length, body.title));
        return repondre({}, 201);
      }
      if (url.includes("/my/projects/7/todoset")) {
        if (statut !== 200) return repondre({ error: { code: statut === 404 ? "not_found" : "boom" } }, statut);
        return repondre({ project_todoset: etat });
      }
      return repondre({ error: { code: "not_found" } }, 404);
    }),
  );
  return { appels, reparer: () => (statut = 200) };
}

function renderPage(entree = "/projets/7/taches") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const region = (nom: string) => screen.getByRole("region", { name: nom });

describe("Tâches d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête : nom, retour aux projets, onglets vers la v1", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" })).toBeInTheDocument();
    expect(within(screen.getByRole("main")).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projets");
    const onglets = screen.getByRole("navigation", { name: "Onglets du projet" });
    expect(within(onglets).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/ouvrir/recording/70");
    expect(within(onglets).getByRole("link", { name: "Documents" })).toHaveAttribute("href", "/ouvrir/recording/71");
    expect(within(onglets).getByRole("link", { name: "Tâches" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "ouvrir dans l'ancienne version" })).toHaveAttribute("href", "/ouvrir/recording/100");
  });

  it("les listes dans l'ordre, les groupes, les badges ; accomplies et liste terminée repliées", async () => {
    stub();
    renderPage();
    const printemps = await screen.findByRole("region", { name: "Printemps" });
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Printemps", "Hiver"]);
    expect(within(printemps).getByText("Avant la reprise de végétation.")).toBeInTheDocument();
    expect(within(printemps).getByRole("heading", { level: 3, name: "Semis" })).toBeInTheDocument();
    expect(within(printemps).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/ouvrir/recording/21");
    expect(within(printemps).getByRole("checkbox", { name: "Tailler les pommiers" })).toHaveAttribute("aria-checked", "false");
    expect(within(printemps).getByRole("img", { name: "Assignée à Julie Exemple, Tom Exemple, Zoé Exemple" })).toHaveTextContent("+1");
    expect(within(printemps).getByText("En retard, échéance :").parentElement).toHaveClass("text-danger-700");
    expect(within(printemps).getByText("1 sous-tâche accomplie sur 3")).toBeInTheDocument();
    expect(within(printemps).getByText("1 accomplie").closest("details")).not.toHaveAttribute("open");
    expect(screen.getByText("Afficher la liste terminée").closest("details")).not.toHaveAttribute("open");
    expect(within(region("Tâches libres")).getByRole("checkbox", { name: "Arroser les semis" })).toBeInTheDocument();
  });

  it("cocher part avec le hub du projet, annonce, et rend le focus à la case suivante", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tailler les pommiers" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/21") && a.method === "PATCH" && a.hub === "2")).toBe(true));
    expect(appels.find((a) => a.url.endsWith("/recordings/21"))?.body).toEqual({ completed: true });
    await waitFor(() => expect(within(region("Printemps")).queryByRole("link", { name: "Tailler les pommiers" })).not.toBeVisible());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("checkbox", { name: "Pailler les buttes" })));
    expect(screen.getAllByRole("status")[0]).toHaveTextContent(/Tailler les pommiers.» est accomplie\./);
  });

  it("la dernière tâche d'un bloc cochée : le focus va au titre du bloc", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Semer les fèves" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 3, name: "Semis" })));
  });

  it("décocher une accomplie la ramène parmi les tâches à faire, le focus la suit", async () => {
    const { appels } = stub();
    renderPage();
    const pli = within(await screen.findByRole("region", { name: "Printemps" })).getByText("1 accomplie").closest("details")!;
    pli.open = true;
    fireEvent.click(within(pli).getByRole("checkbox", { name: "Nettoyer les outils" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/25"))?.body).toEqual({ completed: false }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("checkbox", { name: "Nettoyer les outils" })));
    expect(document.activeElement).toHaveAttribute("aria-checked", "false");
  });

  it("un échec laisse la ligne et le focus en place, et le dit", async () => {
    stub({ echecEcriture: true });
    renderPage();
    const caseTailler = await screen.findByRole("checkbox", { name: "Tailler les pommiers" });
    caseTailler.focus();
    fireEvent.click(caseTailler);
    expect(await screen.findByText("Ça n'a pas marché. Réessaie.")).toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByRole("checkbox", { name: "Tailler les pommiers" }));
    expect(screen.getByRole("checkbox", { name: "Tailler les pommiers" })).toHaveAttribute("aria-checked", "false");
  });

  it("ajouter en fin de liste : titre seul, le champ reste ouvert pour la suivante", async () => {
    const { appels } = stub();
    renderPage();
    const hiverAvant = await screen.findByRole("region", { name: "Printemps" });
    fireEvent.click(within(hiverAvant).getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" }));
    const champ = screen.getByRole("textbox", { name: "Titre de la nouvelle tâche dans la liste « Printemps »" });
    expect(document.activeElement).toBe(champ);
    fireEvent.change(champ, { target: { value: "  Récolter les poires  " } });
    fireEvent.submit(champ);
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todolists/200/todos") && a.method === "POST" && a.hub === "2")).toBe(true));
    expect(appels.find((a) => a.url.endsWith("/todolists/200/todos"))?.body).toEqual({ title: "Récolter les poires" });
    await waitFor(() => expect(within(region("Printemps")).getByRole("link", { name: "Récolter les poires" })).toBeInTheDocument());
    expect(champ).toHaveValue("");
    expect(document.activeElement).toBe(champ);
    fireEvent.keyDown(champ, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toBe(within(region("Printemps")).getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" })));
  });

  it("jeter une tâche libre passe par le todoset", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une tâche dans les tâches libres" }));
    const champ = screen.getByRole("textbox", { name: "Titre de la nouvelle tâche dans les tâches libres" });
    fireEvent.change(champ, { target: { value: "Appeler la pépinière" } });
    fireEvent.submit(champ);
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todosets/100/todos") && a.method === "POST" && a.hub === "2")).toBe(true));
    await waitFor(() => expect(within(region("Tâches libres")).getByRole("link", { name: "Appeler la pépinière" })).toBeInTheDocument());
  });

  it("projet en lecture seule : ni case active, ni ajout", async () => {
    const lecture = structuredClone(BASE);
    lecture.projet.read_only = true;
    stub({ donnees: lecture });
    renderPage();
    expect(await screen.findByText("Lecture seule")).toBeInTheDocument();
    expect(screen.queryAllByRole("checkbox")).toHaveLength(0);
    expect(screen.queryByRole("button", { name: /Ajouter une tâche/ })).not.toBeInTheDocument();
    expect(within(region("Printemps")).getAllByRole("img", { name: "Tâche à faire" }).length).toBeGreaterThan(0);
  });

  it("une série récurrente ne se coche pas", async () => {
    const serie = structuredClone(BASE);
    serie.todoset!.listes[0]!.taches.push(tache(26, "Arroser chaque semaine", { completable: false, recurrente: true }));
    stub({ donnees: serie });
    renderPage();
    await screen.findByRole("region", { name: "Printemps" });
    expect(screen.queryByRole("checkbox", { name: "Arroser chaque semaine" })).not.toBeInTheDocument();
    expect(screen.getByRole("img", { name: "Tâche récurrente" })).toBeInTheDocument();
  });

  it("chargement, puis erreur et « Réessayer » qui rend le focus au titre", async () => {
    const { reparer } = stub({ statut: 500 });
    renderPage();
    expect(screen.getByText("Chargement des tâches…")).toBeInTheDocument();
    expect(await screen.findByText("Impossible de charger les tâches.", {}, { timeout: 5000 })).toBeInTheDocument();
    reparer();
    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    await screen.findByRole("region", { name: "Printemps" });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1 })));
  });

  it("projet introuvable ou inaccessible", async () => {
    stub({ statut: 404 });
    renderPage();
    expect(await screen.findByText(/Ce projet est introuvable/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir mes projets" })).toHaveAttribute("href", "/projets");
  });

  it("vide : sans outil Tâches, ou sans aucune liste", async () => {
    const sansOutil = structuredClone(BASE);
    sansOutil.todoset = null;
    stub({ donnees: sansOutil });
    renderPage();
    expect(await screen.findByText("Ce projet n'a pas d'outil Tâches.")).toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();

    const vide = structuredClone(BASE);
    vide.todoset!.listes = [];
    vide.todoset!.libres = { list_id: null, taches: [], terminees: [] };
    stub({ donnees: vide });
    renderPage();
    expect(await screen.findByText(/Aucune liste pour l'instant/)).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ajouter une tâche dans les tâches libres" })).toBeInTheDocument();
  });
});
