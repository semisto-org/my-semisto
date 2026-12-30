import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectTask, ProjectTasks } from "../../api/projectTodoset";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const task = (id: number, title: string, extra: Partial<ProjectTask> = {}): ProjectTask => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const BASE: ProjectTasks = {
  date: "2026-12-01",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false, outils: { messages: 70, documents: 71 } },
  todoset: {
    id: 100,
    title: "Tâches",
    listes_terminees_affichees: false,
    destinations: [
      { id: 8, name: "Agenda du hub", hq: true },
      { id: 9, name: "Potager collectif", hq: false },
      { id: 12, name: "Verger de Namur", hq: false },
    ],
    libres: { list_id: 101, taches: [task(11, "Arroser les semis")], terminees: [] },
    listes: [
      {
        id: 200, title: "Printemps", description: "Avant la reprise de végétation.", terminee: false,
        taches: [
          task(21, "Tailler les pommiers", { due_on: "2026-11-28", assignees: [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Exemple" }, { id: 8, name: "Zoé Exemple" }], sous_taches: { total: 3, done: 1 } }),
          task(22, "Pailler les buttes", { due_on: "2026-12-10" }),
          task(23, "Commander les plants"),
        ],
        groupes: [{ id: 210, title: "Semis", taches: [task(24, "Semer les fèves")] }],
        terminees: [task(25, "Nettoyer les outils", { completed: true })],
      },
      {
        id: 300, title: "Hiver", description: null, terminee: true,
        taches: [], groupes: [], terminees: [task(31, "Protéger les jeunes plants", { completed: true })],
      },
    ],
  },
};

type Call = { url: string; method: string; hub: string | null; body: unknown };

function stub(options: { data?: ProjectTasks; statut?: number; writingFailure?: boolean; retenir?: boolean; impersonation?: boolean } = {}) {
  const calls: Call[] = [];
  // `retenir` : la case cochée attend `liberer()`, pour agir pendant l'envoi.
  let release = () => {};
  const retained = options.retenir ? new Promise<void>((ok) => (release = ok)) : Promise.resolve();
  // Une copie : cocher change l'état du « serveur », jamais celui des autres tests.
  const state = structuredClone(options.data ?? BASE);
  let status = options.statut ?? 200;
  const all = () => {
    const t = state.todoset!;
    return [t.libres, ...t.listes, ...t.listes.flatMap((l) => l.groupes)];
  };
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
      if (method !== "GET" && options.impersonation) return answer({ error: { code: "impersonation_refused" } }, 403);
      const checkmark = url.match(/\/recordings\/(\d+)$/);
      if (checkmark && method === "PATCH") {
        return retained.then(() => {
          const id = Number(checkmark[1]);
          for (const block of all()) {
            const finished = "terminees" in block ? block.terminees : [];
            const i = block.taches.findIndex((t) => t.id === id);
            if (i >= 0 && body.completed) finished.push({ ...block.taches.splice(i, 1)[0]!, completed: true });
            const j = finished.findIndex((t) => t.id === id);
            if (j >= 0 && !body.completed) block.taches.push({ ...finished.splice(j, 1)[0]!, completed: false });
          }
          for (const l of state.todoset!.listes) {
            l.terminee = l.terminees.length > 0 && l.taches.length === 0 && l.groupes.every((g) => g.taches.length === 0);
          }
          return answer({});
        });
      }
      const addition = url.match(/\/todolists\/(\d+)\/todos$/);
      if (addition) {
        const block = all().find((b) => "id" in b && b.id === Number(addition[1]));
        const id = 900 + calls.length;
        const fresh = task(id, body.title);
        if (body.en_tete) block?.taches.unshift(fresh);
        else if (body.apres) block?.taches.splice(block.taches.findIndex((t) => t.id === body.apres) + 1, 0, fresh);
        else block?.taches.push(fresh);
        return answer({ recording: { id, recordable_type: "Todo", title: body.title } }, 201);
      }
      const archive = url.match(/\/recordings\/(\d+)\/archive$/);
      if (archive && method === "POST") {
        for (const l of state.todoset!.listes) l.groupes = l.groupes.filter((g) => g.id !== Number(archive[1]));
        return answer({}, 201);
      }
      if (url.endsWith("/my/projects/7/todoset") && method === "PATCH") {
        state.todoset!.listes_terminees_affichees = body.listes_terminees_affichees;
        return answer({ project_todoset: { id: 100, listes_terminees_affichees: body.listes_terminees_affichees } });
      }
      const group = url.match(/\/todolists\/(\d+)\/todo_groups$/);
      if (group && method === "POST") {
        const id = 600 + calls.length;
        state.todoset!.listes.find((l) => l.id === Number(group[1]))?.groupes.push({ id, title: body.title, taches: [] });
        return answer({ recording: { id, recordable_type: "TodoGroup", title: body.title } }, 201);
      }
      const renamed = url.match(/\/todo_groups\/(\d+)$/);
      if (renamed && method === "PATCH") {
        for (const l of state.todoset!.listes) for (const g of l.groupes) if (g.id === Number(renamed[1])) g.title = body.title;
        return answer({});
      }
      const assigned = url.match(/\/todos\/(\d+)$/);
      if (assigned && method === "PATCH") {
        return answer({});
      }
      const promoted = url.match(/\/todo_groups\/(\d+)\/promote$/);
      if (promoted && method === "POST") {
        for (const l of [...state.todoset!.listes]) {
          const g = l.groupes.find((x) => x.id === Number(promoted[1]));
          if (!g) continue;
          l.groupes = l.groupes.filter((x) => x !== g);
          state.todoset!.listes.push({ id: g.id, title: g.title, description: null, terminee: false, taches: g.taches, groupes: [], terminees: [] });
        }
        return answer({ recording: { id: Number(promoted[1]), recordable_type: "Todolist" } });
      }
      const demote = url.match(/\/todolists\/(\d+)\/demote$/);
      if (demote && method === "POST") {
        const l = state.todoset!.listes.find((x) => x.id === Number(demote[1]))!;
        state.todoset!.listes = state.todoset!.listes.filter((x) => x !== l);
        state.todoset!.listes.find((x) => x.id === body.target_todolist_id)!.groupes.push({ id: l.id, title: l.title, taches: l.taches }, ...l.groupes);
        return answer({ recording: { id: l.id, recordable_type: "TodoGroup" } });
      }
      const groupOrder = url.match(/\/todolists\/(\d+)\/todo_groups\/reorder$/);
      if (groupOrder && method === "PATCH") {
        const l = state.todoset!.listes.find((x) => x.id === Number(groupOrder[1]))!;
        const ids = (body as { order: { id: number }[] }).order.map((o) => o.id);
        l.groupes.sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
        return new Promise((ok) => ok(new Response(null, { status: 204 })));
      }
      if (url.match(/\/todosets\/\d+\/todolists\/reorder$/) && method === "PATCH") {
        const ids = (body as { order: { id: number }[] }).order.map((o) => o.id);
        state.todoset!.listes.sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
        return new Promise((ok) => ok(new Response(null, { status: 204 })));
      }
      if (url.match(/\/todosets\/\d+\/move$/) && method === "POST") {
        const target = (body as { target_project_id: number }).target_project_id;
        return answer({ moved: true, target_project_id: target, todoset_id: 500 });
      }
      if (url.match(/\/todosets\/\d+\/todolists$/) && method === "POST") {
        const id = 400 + calls.length;
        state.todoset!.listes.push({ id, title: body.title, description: null, terminee: false, taches: [], groupes: [], terminees: [] });
        return answer({ recording: { id, recordable_type: "Todolist", title: body.title } }, 201);
      }
      if (url.match(/\/todosets\/\d+\/todos$/)) {
        state.todoset!.libres.taches.push(task(950 + calls.length, body.title));
        return answer({}, 201);
      }
      if (url.includes("/my/projects/7/todoset")) {
        if (status !== 200) return answer({ error: { code: status === 404 ? "not_found" : "boom" } }, status);
        return answer({ project_todoset: state });
      }
      return answer({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls, repair: () => (status = 200), release: () => release() };
}

function renderPage(entry = "/projects/7/tasks") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const nb = "\u00a0";
const region = (name: string) => screen.getByRole("region", { name: name });

describe("Tâches d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête : nom, retour aux projets, onglets entre écrans v2", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" })).toBeInTheDocument();
    expect(within(screen.getByRole("main")).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projects");
    const tabs = screen.getByRole("navigation", { name: "Onglets du projet" });
    expect(within(tabs).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/projects/7/messages");
    expect(within(tabs).getByRole("link", { name: "Documents" })).toHaveAttribute("href", "/projects/7/documents");
    expect(within(tabs).getByRole("link", { name: "Tâches" })).toHaveAttribute("aria-current", "page");
    expect(within(tabs).queryByRole("link", { name: "Activité" })).toBeNull();
    expect(within(tabs).getAllByRole("link").map((l) => l.textContent).slice(0, 2)).toEqual(["Accueil du projet", "Messages"]);
  });

  it("les listes dans l'ordre, les groupes, les badges ; accomplies et liste terminée repliées", async () => {
    stub();
    renderPage();
    const spring = await screen.findByRole("region", { name: "Printemps" });
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Printemps"]);
    expect(within(spring).getByText("Avant la reprise de végétation.")).toBeInTheDocument();
    expect(within(spring).getByRole("heading", { level: 3, name: "Semis" })).toBeInTheDocument();
    expect(within(spring).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projects/7/todos/21");
    expect(within(spring).getByRole("checkbox", { name: "Tailler les pommiers" })).toHaveAttribute("aria-checked", "false");
    expect(within(spring).getByRole("img", { name: "Assignée à Julie Exemple, Tom Exemple, Zoé Exemple" })).toHaveTextContent("+1");
    expect(within(spring).getByText("En retard, échéance :").parentElement).toHaveClass("text-ton-erreur");
    expect(within(spring).getByText("1 sous-tâche accomplie sur 3")).toBeInTheDocument();
    expect(within(spring).getByText("Afficher la tâche faite").closest("details")).not.toHaveAttribute("open");
    expect(screen.queryByRole("heading", { level: 2, name: "Hiver" })).not.toBeInTheDocument();
    // Une liste a sa page v2.
    expect(within(spring).getByRole("link", { name: "Printemps" })).toHaveAttribute("href", "/projects/7/todolists/200");
    expect(within(region("Tâches libres")).getByRole("checkbox", { name: "Arroser les semis" })).toBeInTheDocument();
  });

  it("cocher part avec le hub du projet, annonce, et rend le focus à la case suivante", async () => {
    const { calls } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tailler les pommiers" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/recordings/21") && a.method === "PATCH" && a.hub === "2")).toBe(true));
    expect(calls.find((a) => a.url.endsWith("/recordings/21"))?.body).toEqual({ completed: true });
    await waitFor(() => expect(within(region("Printemps")).queryByRole("link", { name: "Tailler les pommiers" })).not.toBeVisible());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("checkbox", { name: "Pailler les buttes" })));
    await waitFor(() => expect(screen.getAllByRole("status")[0]).toHaveTextContent(/Tailler les pommiers.» est accomplie\./));
  });

  it("la dernière tâche d'un bloc cochée : le focus va à l'ajout du bloc, plutôt qu'au titre", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Semer les fèves" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Ajouter une tâche dans le groupe « Semis »" })));
  });

  it("le rechargement ne vole pas le focus parti ailleurs pendant l'envoi", async () => {
    const { release } = stub({ retenir: true });
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tailler les pommiers" }));
    // Pendant que la case part, on ouvre l'ajout du groupe et on tape.
    fireEvent.click(screen.getByRole("button", { name: "Ajouter une tâche dans le groupe « Semis »" }));
    const field = screen.getByRole("textbox", { name: "Nouvelle tâche dans le groupe « Semis »" });
    expect(document.activeElement).toBe(field);
    fireEvent.change(field, { target: { value: "Semer les pois" } });
    release();
    await waitFor(() => expect(within(region("Printemps")).queryByRole("link", { name: "Tailler les pommiers" })).not.toBeVisible());
    await waitFor(() => expect(screen.getAllByRole("status")[0]).toHaveTextContent(/est accomplie/));
    expect(document.activeElement).toBe(field);
    expect(field).toHaveValue("Semer les pois");
  });

  it("la liste qui devient terminée se replie : le focus va à la bascule des listes terminées", async () => {
    const data = structuredClone(BASE);
    data.todoset!.listes.push({ id: 500, title: "Taille", description: null, terminee: false, taches: [task(51, "Tailler la haie")], groupes: [], terminees: [] });
    stub({ data });
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tailler la haie" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Afficher les 2 listes terminées" })));
  });

  it("décocher une accomplie la ramène parmi les tâches à faire, le focus la suit", async () => {
    const { calls } = stub();
    renderPage();
    const fold = within(await screen.findByRole("region", { name: "Printemps" })).getByText("Afficher la tâche faite").closest("details")!;
    fold.open = true;
    fireEvent.click(within(fold).getByRole("checkbox", { name: "Nettoyer les outils" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/recordings/25"))?.body).toEqual({ completed: false }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("checkbox", { name: "Nettoyer les outils" })));
    expect(document.activeElement).toHaveAttribute("aria-checked", "false");
  });

  it("un échec laisse la ligne et le focus en place, et le dit", async () => {
    stub({ writingFailure: true });
    renderPage();
    const resizeCheckbox = await screen.findByRole("checkbox", { name: "Tailler les pommiers" });
    resizeCheckbox.focus();
    fireEvent.click(resizeCheckbox);
    expect(await screen.findByText("Ça n'a pas marché. Réessaie.")).toBeInTheDocument();
    expect(document.activeElement).toBe(screen.getByRole("checkbox", { name: "Tailler les pommiers" }));
    expect(screen.getByRole("checkbox", { name: "Tailler les pommiers" })).toHaveAttribute("aria-checked", "false");
  });

  it("ajouter en fin de liste : titre seul, le champ reste ouvert pour la suivante", async () => {
    const { calls } = stub();
    renderPage();
    const hiverBefore = await screen.findByRole("region", { name: "Printemps" });
    fireEvent.click(within(hiverBefore).getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" }));
    const field = screen.getByRole("textbox", { name: "Nouvelle tâche dans la liste « Printemps »" });
    expect(document.activeElement).toBe(field);
    fireEvent.change(field, { target: { value: "  Récolter les poires  " } });
    fireEvent.submit(field);
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/todolists/200/todos") && a.method === "POST" && a.hub === "2")).toBe(true));
    expect(calls.find((a) => a.url.endsWith("/todolists/200/todos"))?.body).toEqual({ title: "Récolter les poires" });
    await waitFor(() => expect(within(region("Printemps")).getByRole("link", { name: "Récolter les poires" })).toBeInTheDocument());
    expect(field).toHaveValue("");
    expect(document.activeElement).toBe(field);
    // Le libellé visible est court ; Échap se lit sur le formulaire, depuis le bouton « Ajouter » aussi.
    expect(screen.getByText("Nouvelle tâche", { selector: "label" })).toHaveAttribute("for", field.id);
    fireEvent.keyDown(within(field.closest("form")!).getByRole("button", { name: "Ajouter" }), { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toBe(within(region("Printemps")).getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" })));
  });

  it("nouvelle liste : un nom, une description ; créée, son titre prend le focus", async () => {
    const { calls } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Nouvelle liste" }));
    const form = screen.getByRole("form", { name: "Nouvelle liste" });
    const name = within(form).getByRole("textbox", { name: "Nom de la liste" });
    expect(document.activeElement).toBe(name);
    // Sans nom : refusé avant l'envoi, le champ le dit.
    fireEvent.click(within(form).getByRole("button", { name: "Créer la liste" }));
    expect(name).toHaveAccessibleDescription("Donne un nom à la liste.");
    expect(calls.some((a) => a.url.endsWith("/todolists"))).toBe(false);

    fireEvent.change(name, { target: { value: "  Été  " } });
    fireEvent.click(within(form).getByRole("button", { name: "Créer la liste" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/todosets/100/todolists") && a.method === "POST" && a.hub === "2")).toBe(true));
    expect(calls.find((a) => a.url.endsWith("/todosets/100/todolists"))?.body).toMatchObject({ title: "Été" });
    await waitFocus("heading", { name: "Été" });
    expect(screen.queryByRole("form", { name: "Nouvelle liste" })).not.toBeInTheDocument();
    expect(await screen.findByText("Liste « Été » créée.")).toBeInTheDocument();
  });

  it("nouvelle liste : Échap referme et rend le focus au bouton ; un refus le dit sur le champ", async () => {
    stub({ writingFailure: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Nouvelle liste" }));
    const name = screen.getByRole("textbox", { name: "Nom de la liste" });
    fireEvent.change(name, { target: { value: "Été" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer la liste" }));
    await waitFor(() => expect(name).toHaveAccessibleDescription("Tu lis ce projet sans pouvoir y écrire."));
    expect(document.activeElement).toBe(name);
    fireEvent.keyDown(name, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Nouvelle liste" })));
  });

  it("jeter une tâche libre passe par le todoset", async () => {
    const { calls } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une tâche dans les tâches libres" }));
    const field = screen.getByRole("textbox", { name: "Nouvelle tâche dans les tâches libres" });
    fireEvent.change(field, { target: { value: "Appeler la pépinière" } });
    fireEvent.submit(field);
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/todosets/100/todos") && a.method === "POST" && a.hub === "2")).toBe(true));
    await waitFor(() => expect(within(region("Tâches libres")).getByRole("link", { name: "Appeler la pépinière" })).toBeInTheDocument());
  });

  it("les listes terminées : la bascule au-dessus des listes, puis l'ordre v1 sans mise à part", async () => {
    const data = structuredClone(BASE);
    // Une liste terminée AVANT une active : dépliée, elle garde sa place.
    data.todoset!.listes.unshift({
      id: 400,
      title: "Automne",
      description: null,
      terminee: true,
      taches: [],
      groupes: [],
      terminees: [task(41, "Ramasser les feuilles", { completed: true, due_on: "2026-10-03" })],
    });
    stub({ data });
    renderPage();
    const toggle = await screen.findByRole("button", { name: "Afficher les 2 listes terminées" });
    expect(toggle).toHaveAttribute("aria-expanded", "false");
    expect(toggle.compareDocumentPosition(screen.getByRole("region", { name: "Printemps" })) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(toggle.compareDocumentPosition(screen.getByRole("region", { name: "Tâches libres" })) & Node.DOCUMENT_POSITION_PRECEDING).toBeTruthy();
    fireEvent.click(toggle);
    expect(screen.getByRole("button", { name: "Masquer les 2 listes terminées" })).toHaveAttribute("aria-expanded", "true");
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Automne", "Printemps", "Hiver"]);
    // Une accomplie garde sa date en jj/mm, jamais « il y a ».
    expect(within(screen.getByRole("region", { name: "Automne" })).getByText("03/10")).toBeInTheDocument();
  });

  it("la préférence retenue déplie les listes terminées dès l'arrivée", async () => {
    const data = structuredClone(BASE);
    data.todoset!.listes_terminees_affichees = true;
    stub({ data });
    renderPage();
    expect(await screen.findByRole("button", { name: "Masquer la liste terminée" })).toHaveAttribute("aria-expanded", "true");
    expect(screen.getByRole("region", { name: "Hiver" })).toBeInTheDocument();
  });

  it("commentaires et notes se disent aux lecteurs d'écran", async () => {
    const data = structuredClone(BASE);
    data.todoset!.listes[0]!.taches[1] = task(22, "Pailler les buttes", { commentaires: 3, notes: true });
    stub({ data });
    renderPage();
    const spring = await screen.findByRole("region", { name: "Printemps" });
    expect(within(spring).getByText("3 commentaires")).toBeInTheDocument();
    expect(within(spring).getByRole("img", { name: "A des notes" })).toBeInTheDocument();
  });

  it("un projet archivé qui n'est pas en lecture seule garde ses cases et ses ajouts", async () => {
    const archive = structuredClone(BASE);
    archive.projet.archived = true;
    stub({ data: archive });
    renderPage();
    expect(await screen.findByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByText("Lecture seule")).not.toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Tailler les pommiers" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" })).toBeInTheDocument();
  });

  it("sans tâche libre, pas de section vide : seul le bouton d'ajout reste", async () => {
    const data = structuredClone(BASE);
    data.todoset!.libres = { list_id: null, taches: [], terminees: [] };
    stub({ data });
    renderPage();
    await screen.findByRole("region", { name: "Printemps" });
    expect(screen.queryByRole("region", { name: "Tâches libres" })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ajouter une tâche dans les tâches libres" })).toBeInTheDocument();
  });

  it("projet en lecture seule : ni case active, ni ajout", async () => {
    const reading = structuredClone(BASE);
    reading.projet.read_only = true;
    stub({ data: reading });
    renderPage();
    expect(await screen.findByText("Lecture seule")).toBeInTheDocument();
    expect(screen.queryAllByRole("checkbox")).toHaveLength(0);
    expect(screen.queryByRole("button", { name: /Ajouter une tâche/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Nouvelle liste" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Actions de la liste/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Déplacer ou copier/ })).not.toBeInTheDocument();
    expect(within(region("Printemps")).getAllByRole("img", { name: "Tâche à faire" }).length).toBeGreaterThan(0);
  });

  it("une série récurrente ne se coche pas", async () => {
    const series = structuredClone(BASE);
    series.todoset!.listes[0]!.taches.push(
      task(26, "Arroser chaque semaine", { completable: false, recurrence: { role: "series", label: "Chaque semaine", series_id: null } }),
      task(27, "Arroser (cette semaine)", { recurrence: { role: "instance", label: "Chaque semaine", series_id: 26 } }),
    );
    stub({ data: series });
    renderPage();
    await screen.findByRole("region", { name: "Printemps" });
    expect(screen.queryByRole("checkbox", { name: "Arroser chaque semaine" })).not.toBeInTheDocument();
    expect(screen.getByRole("img", { name: "Chaque semaine" })).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Arroser (cette semaine)" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir la série (Chaque semaine)" })).toHaveAttribute("href", "/projects/7/todos/26");
  });

  it("chargement, puis erreur et « Réessayer » qui rend le focus au titre", async () => {
    const { repair } = stub({ statut: 500 });
    renderPage();
    expect(screen.getByText("Chargement des tâches…")).toBeInTheDocument();
    expect(await screen.findByText("Impossible de charger les tâches.", {}, { timeout: 5000 })).toBeInTheDocument();
    repair();
    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    await screen.findByRole("region", { name: "Printemps" });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1 })));
  });

  it("projet introuvable ou inaccessible", async () => {
    stub({ statut: 404 });
    renderPage();
    expect(await screen.findByText(/Ce projet est introuvable/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir mes projets" })).toHaveAttribute("href", "/projects");
  });

  it("vide : sans outil Tâches, ou sans aucune liste", async () => {
    const withoutTool = structuredClone(BASE);
    withoutTool.todoset = null;
    stub({ data: withoutTool });
    renderPage();
    expect(await screen.findByText("Ce projet n'a pas d'outil Tâches.")).toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();

    const empty = structuredClone(BASE);
    empty.todoset!.listes = [];
    empty.todoset!.libres = { list_id: null, taches: [], terminees: [] };
    stub({ data: empty });
    renderPage();
    expect(await screen.findByText("Pas encore de tâche")).toBeInTheDocument();
    // Le bouton de l'état vide ouvre le formulaire ; « Annuler » lui rend le focus.
    fireEvent.click(screen.getByRole("button", { name: "Nouvelle liste" }));
    fireEvent.click(within(screen.getByRole("form", { name: "Nouvelle liste" })).getByRole("button", { name: "Annuler" }));
    expect(screen.getByRole("button", { name: "Nouvelle liste" })).toHaveFocus();
    expect(screen.getByRole("button", { name: "Ajouter une tâche dans les tâches libres" })).toBeInTheDocument();
  });


  describe("gestes de la v1 portés (insérer, archiver un groupe, retenir les listes terminées)", () => {
    it("insérer une tâche sous une tâche : le formulaire s'ouvre sous la ligne, envoie apres, la nouvelle prend sa place et le focus", async () => {
      const { calls } = stub();
      renderPage();
      const button = await screen.findByRole("button", { name: `Insérer une tâche sous «${nb}Tailler les pommiers${nb}»` });
      expect(button.className).toContain("h-11");
      fireEvent.click(button);
      const field = screen.getByRole("textbox", { name: `Nouvelle tâche dans sous «${nb}Tailler les pommiers${nb}»` });
      expect(document.activeElement).toBe(field);
      expect(field.closest("li")).toBe(button.closest("li"));
      fireEvent.change(field, { target: { value: "Ramasser les branches" } });
      fireEvent.submit(field);
      await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todolists/200/todos"))?.body).toEqual({ title: "Ramasser les branches", apres: 21 }));
      await waitFor(() =>
        expect(within(region("Printemps")).getAllByRole("checkbox", { name: (n) => !n.startsWith("Sélectionner") }).slice(0, 3).map((c) => c.getAttribute("aria-label"))).toEqual([
          "Tailler les pommiers",
          "Ramasser les branches",
          "Pailler les buttes",
        ]),
      );
      await waitFor(() => expect(document.activeElement).toBe(within(region("Printemps")).getByRole("checkbox", { name: "Ramasser les branches" })));
    });

    it("sous une tâche d'un groupe, l'ajout vise le groupe ; pas d'insertion sous une accomplie ni en lecture seule", async () => {
      const { calls } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: `Insérer une tâche sous «${nb}Semer les fèves${nb}»` }));
      const field = screen.getByRole("textbox", { name: /sous/ });
      fireEvent.change(field, { target: { value: "Semer les pois" } });
      fireEvent.submit(field);
      await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todolists/210/todos"))?.body).toEqual({ title: "Semer les pois", apres: 24 }));
      expect(screen.queryByRole("button", { name: /Insérer une tâche sous .*Nettoyer les outils/ })).toBeNull();
      cleanup();
      stub({ data: { ...structuredClone(BASE), projet: { ...BASE.projet, read_only: true } } });
      renderPage();
      await screen.findByRole("region", { name: "Printemps" });
      expect(screen.queryByRole("button", { name: /Insérer une tâche/ })).toBeNull();
    });

    it("archiver un groupe, depuis son menu : POST /recordings/:id/archive, annoncé, le focus va au titre de la liste", async () => {
      const { calls } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(within(screen.getByRole("menu", { name: "Actions du groupe Semis" })).getByRole("menuitem", { name: "Archiver le groupe" }));
      await waitFor(() => expect(calls.find((a) => a.url.endsWith("/recordings/210/archive"))).toMatchObject({ method: "POST", hub: "2" }));
      await waitFor(() => expect(screen.queryByRole("heading", { name: "Semis" })).toBeNull());
      await waitFor(() => expect(document.activeElement).toBe(document.getElementById("liste-200")));
      await waitFor(() => expect(screen.getAllByRole("status").some((r) => r.textContent === "Groupe « Semis » archivé.")).toBe(true));
    });

    it("archiver un groupe refusé : annoncé, le groupe reste", async () => {
      stub({ writingFailure: true });
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Archiver le groupe" }));
      await waitFor(() => expect(screen.getAllByRole("status").some((r) => r.textContent === "Le groupe « Semis » n'a pas pu être archivé.")).toBe(true));
      expect(screen.getByRole("heading", { name: "Semis" })).toBeInTheDocument();
    });

    it("« Afficher les listes terminées » est retenu pour la personne : PATCH …/todoset, dans le hub du projet", async () => {
      const { calls } = stub();
      renderPage();
      const toggle = await screen.findByRole("button", { name: "Afficher la liste terminée" });
      expect(toggle.className).toContain("min-h-11");
      fireEvent.click(toggle);
      await waitFor(() => expect(calls.find((a) => a.method === "PATCH" && a.url.endsWith("/my/projects/7/todoset"))).toMatchObject({ hub: "2", body: { listes_terminees_affichees: true } }));
      expect(await screen.findByRole("button", { name: "Masquer la liste terminée" })).toHaveAttribute("aria-expanded", "true");
      expect(screen.getByRole("region", { name: "Hiver" })).toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Masquer la liste terminée" }));
      await waitFor(() => expect(calls.filter((a) => a.method === "PATCH" && a.url.endsWith("/my/projects/7/todoset")).map((a) => (a.body as { listes_terminees_affichees: boolean }).listes_terminees_affichees)).toEqual([true, false]));
      await waitFor(() => expect(screen.queryByRole("region", { name: "Hiver" })).toBeNull());
    });

    it("si le choix n'a pas pu être retenu, la vue revient en arrière et le dit sur le bouton, qui garde le focus", async () => {
      stub({ writingFailure: true });
      renderPage();
      const toggle = await screen.findByRole("button", { name: "Afficher la liste terminée" });
      toggle.focus();
      fireEvent.click(toggle);
      const alert = await screen.findByText("Ton choix n'a pas pu être retenu. Réessaie.");
      expect(alert).toHaveAttribute("role", "alert");
      expect(toggle.getAttribute("aria-describedby")).toBe(alert.id);
      expect(toggle).toHaveAttribute("aria-expanded", "false");
      expect(screen.queryByRole("region", { name: "Hiver" })).toBeNull();
      expect(document.activeElement).toBe(toggle);
    });
    it("en prise d'identité, le choix n'est pas retenu mais la vue bascule quand même, sans alerte", async () => {
      stub({ impersonation: true });
      renderPage();
      const toggle = await screen.findByRole("button", { name: "Afficher la liste terminée" });
      fireEvent.click(toggle);
      expect(await screen.findByRole("region", { name: "Hiver" })).toBeInTheDocument();
      await waitFor(() => expect(screen.getByRole("button", { name: "Masquer la liste terminée" })).toHaveAttribute("aria-expanded", "true"));
      await new Promise((r) => setTimeout(r, 20));
      expect(screen.queryByText("Ton choix n'a pas pu être retenu. Réessaie.")).toBeNull();
      expect(screen.getByRole("region", { name: "Hiver" })).toBeInTheDocument();
    });
  });

  describe("organiser l'outil", () => {
    async function listMenu(name: string) {
      const button = await screen.findByRole("button", { name: `Actions de la liste ${name}` });
      fireEvent.click(button);
      const menu = await screen.findByRole("menu", { name: `Actions de la liste ${name}` });
      return { bouton: button, menu };
    }

    it("plus de renvoi à l'ancienne version : déplacer, groupes et ordre sont derrière ···", async () => {
      stub();
      renderPage();
      await screen.findByRole("heading", { level: 2, name: "Printemps" });
      expect(screen.queryByRole("link", { name: "ouvrir dans l'ancienne version" })).not.toBeInTheDocument();
      expect(screen.getByRole("button", { name: "Déplacer les listes vers un autre projet" })).toBeInTheDocument();
      // Chrome always-visible: insert task stays; list management lives in ···.
      expect(screen.queryByRole("button", { name: "Insérer une tâche en tête de la liste Printemps" })).not.toBeInTheDocument();
      expect(screen.queryByRole("link", { name: /Déplacer ou copier/ })).not.toBeInTheDocument();
      expect(screen.queryByRole("button", { name: /Ajouter un groupe/ })).not.toBeInTheDocument();
      expect(screen.queryByRole("menuitem", { name: /Monter la liste/ })).not.toBeInTheDocument();
      const { menu } = await listMenu("Printemps");
      expect(within(menu).getByRole("menuitem", { name: "Déplacer ou copier la liste Printemps" })).toHaveAttribute(
        "href",
        "/projects/7/todolists/200#gestes-de-l-element",
      );
      expect(within(menu).getByRole("menuitem", { name: "Ajouter un groupe à la liste Printemps" })).toBeInTheDocument();
      // Une seule liste visible (Hiver terminée repliée) : pas d'ordre, comme BoutonsOrdre.
      expect(within(menu).queryByRole("menuitem", { name: /Monter la liste/ })).not.toBeInTheDocument();
    });

    it("déplacer l'outil : la destination se cherche, est exigée, puis l'outil part et on arrive dans l'autre projet", async () => {
      const { calls } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Déplacer les listes vers un autre projet" }));
      const form = await screen.findByRole("form", { name: "Déplacer les listes vers un autre projet" });
      expect(within(form).getByText(/Les 2 listes de cet outil et leurs tâches partent/)).toBeInTheDocument();
      // Sans choix : l'erreur est rattachée au champ, le focus y va.
      fireEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
      const field = within(form).getByRole("combobox", { name: "Projet de destination" });
      expect(await within(form).findByText("Choisis le projet de destination.")).toBeInTheDocument();
      expect(field).toHaveAttribute("aria-invalid", "true");
      await waitFor(() => expect(field).toHaveFocus());
      // On cherche en tapant.
      fireEvent.change(field, { target: { value: "verg" } });
      fireEvent.click(await screen.findByRole("option", { name: "Verger de Namur" }));
      expect(screen.queryByRole("option", { name: "Potager collectif" })).not.toBeInTheDocument();
      fireEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
      await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/todosets/100/move"))).toBe(true));
      const move = calls.find((a) => a.url.endsWith("/todosets/100/move"))!;
      expect(move.body).toEqual({ target_project_id: 12 });
      expect(move.hub).toBe("2");
    });

    it("déplacer l'outil refusé : le message est dit, rien ne bouge", async () => {
      stub({ writingFailure: true });
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Déplacer les listes vers un autre projet" }));
      const form = await screen.findByRole("form", { name: "Déplacer les listes vers un autre projet" });
      const field = within(form).getByRole("combobox", { name: "Projet de destination" });
      fireEvent.change(field, { target: { value: "potager" } });
      fireEvent.click(await screen.findByRole("option", { name: "Potager collectif" }));
      fireEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
      expect(await within(form).findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    });

    it("ajouter un groupe : le nom est exigé, le groupe naît dans la liste et son titre prend le focus", async () => {
      const { calls } = stub();
      renderPage();
      await screen.findByRole("heading", { level: 2, name: "Printemps" });
      const { menu } = await listMenu("Printemps");
      fireEvent.click(within(menu).getByRole("menuitem", { name: "Ajouter un groupe à la liste Printemps" }));
      const form = screen.getByRole("form", { name: "Ajouter un groupe à la liste Printemps" });
      const field = within(form).getByLabelText("Nom du groupe");
      await waitFor(() => expect(field).toHaveFocus());
      fireEvent.click(within(form).getByRole("button", { name: "Ajouter le groupe" }));
      expect(await within(form).findByRole("alert")).toHaveTextContent("Donne un nom au groupe.");
      expect(field).toHaveAttribute("aria-invalid", "true");
      expect(field).toHaveFocus();
      fireEvent.change(field, { target: { value: "Récoltes" } });
      fireEvent.click(within(form).getByRole("button", { name: "Ajouter le groupe" }));
      await screen.findByRole("heading", { level: 3, name: "Récoltes" });
      await waitFocus("heading", { name: "Récoltes" });
      const call = calls.find((a) => a.url.endsWith("/todolists/200/todo_groups"))!;
      expect(call.body).toEqual({ title: "Récoltes" });
      expect(call.hub).toBe("2");
    });

    it("renommer un groupe : depuis son menu ou au double clic, Échap annule", async () => {
      const { calls } = stub();
      renderPage();
      await screen.findByRole("heading", { level: 3, name: "Semis" });
      fireEvent.click(screen.getByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Renommer le groupe" }));
      const field = screen.getByRole("textbox", { name: "Nom du groupe Semis" });
      await waitFor(() => expect(field).toHaveFocus());
      fireEvent.keyDown(field, { key: "Escape" });
      await waitFor(() => expect(screen.queryByRole("textbox", { name: "Nom du groupe Semis" })).toBeNull());
      fireEvent.doubleClick(screen.getByText("Semis", { selector: "h3 span" }));
      const field2 = screen.getByRole("textbox", { name: "Nom du groupe Semis" });
      fireEvent.change(field2, { target: { value: "Semis sous abri" } });
      fireEvent.keyDown(field2, { key: "Enter" });
      await screen.findByRole("heading", { level: 3, name: "Semis sous abri" });
      expect(calls.find((a) => a.url.endsWith("/todo_groups/210") && a.method === "PATCH")?.body).toEqual({ title: "Semis sous abri" });
    });

    it("transformer un groupe en liste : POST /todo_groups/:id/promote, la liste apparaît", async () => {
      const { calls } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Transformer en liste" }));
      await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todo_groups/210/promote"))).toMatchObject({ method: "POST", hub: "2" }));
      expect(await screen.findByRole("heading", { level: 2, name: "Semis" })).toBeInTheDocument();
      await waitFor(() => expect(screen.getAllByRole("status").some((r) => r.textContent === "Le groupe « Semis » est maintenant une liste.")).toBe(true));
    });

    it("transformer une liste en groupe d'une autre liste : on choisit la liste, elle devient un groupe", async () => {
      const data = structuredClone(BASE);
      data.todoset!.listes[1]!.terminee = false;
      data.todoset!.listes[1]!.taches = [task(32, "Tailler les arbres nus")];
      const { calls } = stub({ data });
      renderPage();
      const hiver = await listMenu("Hiver");
      fireEvent.click(within(hiver.menu).getByRole("menuitem", { name: "Transformer en groupe d'une autre liste" }));
      const form = screen.getByRole("form", { name: "Transformer la liste « Hiver » en groupe d'une autre liste" });
      fireEvent.click(within(form).getByRole("button", { name: "Transformer en groupe" }));
      expect(await within(form).findByRole("alert")).toHaveTextContent("Choisis la liste qui va accueillir ce groupe.");
      const field = within(form).getByRole("combobox", { name: "Devenir un groupe de la liste" });
      fireEvent.focus(field);
      fireEvent.change(field, { target: { value: "Print" } });
      fireEvent.click(await screen.findByRole("option", { name: "Printemps" }));
      fireEvent.click(within(form).getByRole("button", { name: "Transformer en groupe" }));
      await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todolists/300/demote"))?.body).toEqual({ target_todolist_id: 200 }));
      expect(await screen.findByRole("heading", { level: 3, name: "Hiver" })).toBeInTheDocument();
    });

    it("assigner depuis la ligne : le bouton ouvre le choix des personnes, Enregistrer envoie PATCH /todos/:id", async () => {
      const data = structuredClone(BASE);
      data.todoset!.personnes = [
        { id: 41, name: "Alice Martin" },
        { id: 42, name: "Bruno Leroy" },
      ];
      const { calls } = stub({ data });
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Assigner « Pailler les buttes »" }));
      const form = screen.getByRole("form", { name: "Assigner « Pailler les buttes »" });
      const field = within(form).getByRole("searchbox");
      await waitFor(() => expect(field).toHaveFocus());
      fireEvent.change(field, { target: { value: "bru" } });
      fireEvent.click(within(form).getByRole("button", { name: "Ajouter Bruno Leroy" }));
      fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
      await waitFor(() => expect(calls.find((a) => a.url.endsWith("/todos/22") && a.method === "PATCH")?.body).toMatchObject({ assignee_ids: [42] }));
      await waitFor(() => expect(screen.queryByRole("form", { name: "Assigner « Pailler les buttes »" })).toBeNull());
    });

    it("monter et descendre : l'ordre complet est envoyé, annoncé, et le focus reste sur le bouton", async () => {
      const data = structuredClone(BASE);
      data.todoset!.listes[1]!.terminee = false;
      data.todoset!.listes[1]!.taches = [task(32, "Tailler les arbres nus")];
      data.todoset!.listes[1]!.terminees = [];
      const { calls } = stub({ data });
      renderPage();
      await screen.findByRole("heading", { level: 2, name: "Hiver" });
      // La première liste ne monte pas : l'item reste là, mais grisé.
      const spring = await listMenu("Printemps");
      expect(within(spring.menu).getByRole("menuitem", { name: "Monter la liste Printemps" })).toHaveAttribute("aria-disabled", "true");
      fireEvent.keyDown(spring.menu, { key: "Escape" });
      const hiver = await listMenu("Hiver");
      fireEvent.click(within(hiver.menu).getByRole("menuitem", { name: "Monter la liste Hiver" }));
      await waitFor(() => expect(calls.some((a) => a.url.endsWith("/todosets/100/todolists/reorder"))).toBe(true));
      expect(calls.find((a) => a.url.endsWith("/todolists/reorder"))?.body).toEqual({
        order: [
          { id: 300, position: 0 },
          { id: 200, position: 1 },
        ],
      });
      const titles = async () => (await screen.findAllByRole("heading", { level: 2 })).map((h) => h.textContent).filter((t) => t === "Hiver" || t === "Printemps");
      await waitFor(async () => expect(await titles()).toEqual(["Hiver", "Printemps"]));
      expect(await screen.findByText("Liste « Hiver » déplacée : 1 sur 2.")).toBeInTheDocument();
      await waitFor(() => expect(screen.getByRole("menuitem", { name: "Monter la liste Hiver" })).toHaveFocus());
    });

    it("l'ordre des groupes passe par la liste", async () => {
      const data = structuredClone(BASE);
      data.todoset!.listes[0]!.groupes.push({ id: 211, title: "Plantations", taches: [] });
      const { calls } = stub({ data });
      renderPage();
      await screen.findByRole("heading", { level: 3, name: "Plantations" });
      fireEvent.click(screen.getByRole("button", { name: "Actions du groupe Plantations" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Monter" }));
      await waitFor(() => expect(calls.some((a) => a.url.endsWith("/todolists/200/todo_groups/reorder"))).toBe(true));
      expect(calls.find((a) => a.url.endsWith("/todo_groups/reorder"))?.body).toEqual({
        order: [
          { id: 211, position: 0 },
          { id: 210, position: 1 },
        ],
      });
    });

    it("lecture seule : aucun geste d'organisation", async () => {
      const data = structuredClone(BASE);
      data.projet.read_only = true;
      data.todoset!.destinations = [];
      stub({ data });
      renderPage();
      await screen.findByRole("heading", { level: 2, name: "Printemps" });
      expect(screen.queryByRole("button", { name: /Actions de la liste/ })).not.toBeInTheDocument();
      expect(screen.queryByRole("button", { name: /Ajouter un groupe/ })).not.toBeInTheDocument();
      expect(screen.queryByRole("button", { name: /Monter la liste/ })).not.toBeInTheDocument();
      expect(screen.queryByRole("button", { name: "Déplacer les listes vers un autre projet" })).not.toBeInTheDocument();
      expect(screen.queryByRole("button", { name: /Renommer le groupe/ })).not.toBeInTheDocument();
    });
  });
});
