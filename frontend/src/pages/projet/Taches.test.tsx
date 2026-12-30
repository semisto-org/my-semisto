import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TacheProjet, TachesDuProjet } from "../../api/projectTodoset";
import { attendreFocus } from "../../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tache = (id: number, title: string, extra: Partial<TacheProjet> = {}): TacheProjet => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const BASE: TachesDuProjet = {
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

function stub(options: { donnees?: TachesDuProjet; statut?: number; echecEcriture?: boolean; retenir?: boolean; priseIdentite?: boolean } = {}) {
  const appels: Appel[] = [];
  // `retenir` : la case cochée attend `liberer()`, pour agir pendant l'envoi.
  let liberer = () => {};
  const retenue = options.retenir ? new Promise<void>((ok) => (liberer = ok)) : Promise.resolve();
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
      if (method !== "GET" && options.priseIdentite) return repondre({ error: { code: "impersonation_refused" } }, 403);
      const coche = url.match(/\/recordings\/(\d+)$/);
      if (coche && method === "PATCH") {
        return retenue.then(() => {
          const id = Number(coche[1]);
          for (const bloc of toutes()) {
            const terminees = "terminees" in bloc ? bloc.terminees : [];
            const i = bloc.taches.findIndex((t) => t.id === id);
            if (i >= 0 && body.completed) terminees.push({ ...bloc.taches.splice(i, 1)[0]!, completed: true });
            const j = terminees.findIndex((t) => t.id === id);
            if (j >= 0 && !body.completed) bloc.taches.push({ ...terminees.splice(j, 1)[0]!, completed: false });
          }
          for (const l of etat.todoset!.listes) {
            l.terminee = l.terminees.length > 0 && l.taches.length === 0 && l.groupes.every((g) => g.taches.length === 0);
          }
          return repondre({});
        });
      }
      const ajout = url.match(/\/todolists\/(\d+)\/todos$/);
      if (ajout) {
        const bloc = toutes().find((b) => "id" in b && b.id === Number(ajout[1]));
        const id = 900 + appels.length;
        const nouvelle = tache(id, body.title);
        if (body.en_tete) bloc?.taches.unshift(nouvelle);
        else if (body.apres) bloc?.taches.splice(bloc.taches.findIndex((t) => t.id === body.apres) + 1, 0, nouvelle);
        else bloc?.taches.push(nouvelle);
        return repondre({ recording: { id, recordable_type: "Todo", title: body.title } }, 201);
      }
      const archive = url.match(/\/recordings\/(\d+)\/archive$/);
      if (archive && method === "POST") {
        for (const l of etat.todoset!.listes) l.groupes = l.groupes.filter((g) => g.id !== Number(archive[1]));
        return repondre({}, 201);
      }
      if (url.endsWith("/my/projects/7/todoset") && method === "PATCH") {
        etat.todoset!.listes_terminees_affichees = body.listes_terminees_affichees;
        return repondre({ project_todoset: { id: 100, listes_terminees_affichees: body.listes_terminees_affichees } });
      }
      const groupe = url.match(/\/todolists\/(\d+)\/todo_groups$/);
      if (groupe && method === "POST") {
        const id = 600 + appels.length;
        etat.todoset!.listes.find((l) => l.id === Number(groupe[1]))?.groupes.push({ id, title: body.title, taches: [] });
        return repondre({ recording: { id, recordable_type: "TodoGroup", title: body.title } }, 201);
      }
      const renomme = url.match(/\/todo_groups\/(\d+)$/);
      if (renomme && method === "PATCH") {
        for (const l of etat.todoset!.listes) for (const g of l.groupes) if (g.id === Number(renomme[1])) g.title = body.title;
        return repondre({});
      }
      const assigne = url.match(/\/todos\/(\d+)$/);
      if (assigne && method === "PATCH") {
        return repondre({});
      }
      const promu = url.match(/\/todo_groups\/(\d+)\/promote$/);
      if (promu && method === "POST") {
        for (const l of [...etat.todoset!.listes]) {
          const g = l.groupes.find((x) => x.id === Number(promu[1]));
          if (!g) continue;
          l.groupes = l.groupes.filter((x) => x !== g);
          etat.todoset!.listes.push({ id: g.id, title: g.title, description: null, terminee: false, taches: g.taches, groupes: [], terminees: [] });
        }
        return repondre({ recording: { id: Number(promu[1]), recordable_type: "Todolist" } });
      }
      const demote = url.match(/\/todolists\/(\d+)\/demote$/);
      if (demote && method === "POST") {
        const l = etat.todoset!.listes.find((x) => x.id === Number(demote[1]))!;
        etat.todoset!.listes = etat.todoset!.listes.filter((x) => x !== l);
        etat.todoset!.listes.find((x) => x.id === body.target_todolist_id)!.groupes.push({ id: l.id, title: l.title, taches: l.taches }, ...l.groupes);
        return repondre({ recording: { id: l.id, recordable_type: "TodoGroup" } });
      }
      const ordreGroupes = url.match(/\/todolists\/(\d+)\/todo_groups\/reorder$/);
      if (ordreGroupes && method === "PATCH") {
        const l = etat.todoset!.listes.find((x) => x.id === Number(ordreGroupes[1]))!;
        const ids = (body as { order: { id: number }[] }).order.map((o) => o.id);
        l.groupes.sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
        return new Promise((ok) => ok(new Response(null, { status: 204 })));
      }
      if (url.match(/\/todosets\/\d+\/todolists\/reorder$/) && method === "PATCH") {
        const ids = (body as { order: { id: number }[] }).order.map((o) => o.id);
        etat.todoset!.listes.sort((a, b) => ids.indexOf(a.id) - ids.indexOf(b.id));
        return new Promise((ok) => ok(new Response(null, { status: 204 })));
      }
      if (url.match(/\/todosets\/\d+\/move$/) && method === "POST") {
        const cible = (body as { target_project_id: number }).target_project_id;
        return repondre({ moved: true, target_project_id: cible, todoset_id: 500 });
      }
      if (url.match(/\/todosets\/\d+\/todolists$/) && method === "POST") {
        const id = 400 + appels.length;
        etat.todoset!.listes.push({ id, title: body.title, description: null, terminee: false, taches: [], groupes: [], terminees: [] });
        return repondre({ recording: { id, recordable_type: "Todolist", title: body.title } }, 201);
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
  return { appels, reparer: () => (statut = 200), liberer: () => liberer() };
}

function renderPage(entree = "/projects/7/tasks") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const nb = "\u00a0";
const region = (nom: string) => screen.getByRole("region", { name: nom });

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
    const onglets = screen.getByRole("navigation", { name: "Onglets du projet" });
    expect(within(onglets).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/projects/7/messages");
    expect(within(onglets).getByRole("link", { name: "Documents" })).toHaveAttribute("href", "/projects/7/documents");
    expect(within(onglets).getByRole("link", { name: "Tâches" })).toHaveAttribute("aria-current", "page");
    expect(within(onglets).queryByRole("link", { name: "Activité" })).toBeNull();
    expect(within(onglets).getAllByRole("link").map((l) => l.textContent).slice(0, 2)).toEqual(["Accueil du projet", "Messages"]);
  });

  it("les listes dans l'ordre, les groupes, les badges ; accomplies et liste terminée repliées", async () => {
    stub();
    renderPage();
    const printemps = await screen.findByRole("region", { name: "Printemps" });
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Printemps"]);
    expect(within(printemps).getByText("Avant la reprise de végétation.")).toBeInTheDocument();
    expect(within(printemps).getByRole("heading", { level: 3, name: "Semis" })).toBeInTheDocument();
    expect(within(printemps).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projects/7/todos/21");
    expect(within(printemps).getByRole("checkbox", { name: "Tailler les pommiers" })).toHaveAttribute("aria-checked", "false");
    expect(within(printemps).getByRole("img", { name: "Assignée à Julie Exemple, Tom Exemple, Zoé Exemple" })).toHaveTextContent("+1");
    expect(within(printemps).getByText("En retard, échéance :").parentElement).toHaveClass("text-ton-erreur");
    expect(within(printemps).getByText("1 sous-tâche accomplie sur 3")).toBeInTheDocument();
    expect(within(printemps).getByText("Afficher la tâche faite").closest("details")).not.toHaveAttribute("open");
    expect(screen.queryByRole("heading", { level: 2, name: "Hiver" })).not.toBeInTheDocument();
    // Une liste a sa page v2.
    expect(within(printemps).getByRole("link", { name: "Printemps" })).toHaveAttribute("href", "/projects/7/todolists/200");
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
    await waitFor(() => expect(screen.getAllByRole("status")[0]).toHaveTextContent(/Tailler les pommiers.» est accomplie\./));
  });

  it("la dernière tâche d'un bloc cochée : le focus va à l'ajout du bloc, plutôt qu'au titre", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Semer les fèves" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Ajouter une tâche dans le groupe « Semis »" })));
  });

  it("le rechargement ne vole pas le focus parti ailleurs pendant l'envoi", async () => {
    const { liberer } = stub({ retenir: true });
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tailler les pommiers" }));
    // Pendant que la case part, on ouvre l'ajout du groupe et on tape.
    fireEvent.click(screen.getByRole("button", { name: "Ajouter une tâche dans le groupe « Semis »" }));
    const champ = screen.getByRole("textbox", { name: "Nouvelle tâche dans le groupe « Semis »" });
    expect(document.activeElement).toBe(champ);
    fireEvent.change(champ, { target: { value: "Semer les pois" } });
    liberer();
    await waitFor(() => expect(within(region("Printemps")).queryByRole("link", { name: "Tailler les pommiers" })).not.toBeVisible());
    await waitFor(() => expect(screen.getAllByRole("status")[0]).toHaveTextContent(/est accomplie/));
    expect(document.activeElement).toBe(champ);
    expect(champ).toHaveValue("Semer les pois");
  });

  it("la liste qui devient terminée se replie : le focus va à la bascule des listes terminées", async () => {
    const donnees = structuredClone(BASE);
    donnees.todoset!.listes.push({ id: 500, title: "Taille", description: null, terminee: false, taches: [tache(51, "Tailler la haie")], groupes: [], terminees: [] });
    stub({ donnees });
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tailler la haie" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Afficher les 2 listes terminées" })));
  });

  it("décocher une accomplie la ramène parmi les tâches à faire, le focus la suit", async () => {
    const { appels } = stub();
    renderPage();
    const pli = within(await screen.findByRole("region", { name: "Printemps" })).getByText("Afficher la tâche faite").closest("details")!;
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
    const champ = screen.getByRole("textbox", { name: "Nouvelle tâche dans la liste « Printemps »" });
    expect(document.activeElement).toBe(champ);
    fireEvent.change(champ, { target: { value: "  Récolter les poires  " } });
    fireEvent.submit(champ);
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todolists/200/todos") && a.method === "POST" && a.hub === "2")).toBe(true));
    expect(appels.find((a) => a.url.endsWith("/todolists/200/todos"))?.body).toEqual({ title: "Récolter les poires" });
    await waitFor(() => expect(within(region("Printemps")).getByRole("link", { name: "Récolter les poires" })).toBeInTheDocument());
    expect(champ).toHaveValue("");
    expect(document.activeElement).toBe(champ);
    // Le libellé visible est court ; Échap se lit sur le formulaire, depuis le bouton « Ajouter » aussi.
    expect(screen.getByText("Nouvelle tâche", { selector: "label" })).toHaveAttribute("for", champ.id);
    fireEvent.keyDown(within(champ.closest("form")!).getByRole("button", { name: "Ajouter" }), { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toBe(within(region("Printemps")).getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" })));
  });

  it("nouvelle liste : un nom, une description ; créée, son titre prend le focus", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Nouvelle liste" }));
    const formulaire = screen.getByRole("form", { name: "Nouvelle liste" });
    const nom = within(formulaire).getByRole("textbox", { name: "Nom de la liste" });
    expect(document.activeElement).toBe(nom);
    // Sans nom : refusé avant l'envoi, le champ le dit.
    fireEvent.click(within(formulaire).getByRole("button", { name: "Créer la liste" }));
    expect(nom).toHaveAccessibleDescription("Donne un nom à la liste.");
    expect(appels.some((a) => a.url.endsWith("/todolists"))).toBe(false);

    fireEvent.change(nom, { target: { value: "  Été  " } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Créer la liste" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todosets/100/todolists") && a.method === "POST" && a.hub === "2")).toBe(true));
    expect(appels.find((a) => a.url.endsWith("/todosets/100/todolists"))?.body).toMatchObject({ title: "Été" });
    await attendreFocus("heading", { name: "Été" });
    expect(screen.queryByRole("form", { name: "Nouvelle liste" })).not.toBeInTheDocument();
    expect(await screen.findByText("Liste « Été » créée.")).toBeInTheDocument();
  });

  it("nouvelle liste : Échap referme et rend le focus au bouton ; un refus le dit sur le champ", async () => {
    stub({ echecEcriture: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Nouvelle liste" }));
    const nom = screen.getByRole("textbox", { name: "Nom de la liste" });
    fireEvent.change(nom, { target: { value: "Été" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer la liste" }));
    await waitFor(() => expect(nom).toHaveAccessibleDescription("Tu lis ce projet sans pouvoir y écrire."));
    expect(document.activeElement).toBe(nom);
    fireEvent.keyDown(nom, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Nouvelle liste" })));
  });

  it("jeter une tâche libre passe par le todoset", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une tâche dans les tâches libres" }));
    const champ = screen.getByRole("textbox", { name: "Nouvelle tâche dans les tâches libres" });
    fireEvent.change(champ, { target: { value: "Appeler la pépinière" } });
    fireEvent.submit(champ);
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todosets/100/todos") && a.method === "POST" && a.hub === "2")).toBe(true));
    await waitFor(() => expect(within(region("Tâches libres")).getByRole("link", { name: "Appeler la pépinière" })).toBeInTheDocument());
  });

  it("les listes terminées : la bascule au-dessus des listes, puis l'ordre v1 sans mise à part", async () => {
    const donnees = structuredClone(BASE);
    // Une liste terminée AVANT une active : dépliée, elle garde sa place.
    donnees.todoset!.listes.unshift({
      id: 400,
      title: "Automne",
      description: null,
      terminee: true,
      taches: [],
      groupes: [],
      terminees: [tache(41, "Ramasser les feuilles", { completed: true, due_on: "2026-10-03" })],
    });
    stub({ donnees });
    renderPage();
    const bascule = await screen.findByRole("button", { name: "Afficher les 2 listes terminées" });
    expect(bascule).toHaveAttribute("aria-expanded", "false");
    expect(bascule.compareDocumentPosition(screen.getByRole("region", { name: "Printemps" })) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(bascule.compareDocumentPosition(screen.getByRole("region", { name: "Tâches libres" })) & Node.DOCUMENT_POSITION_PRECEDING).toBeTruthy();
    fireEvent.click(bascule);
    expect(screen.getByRole("button", { name: "Masquer les 2 listes terminées" })).toHaveAttribute("aria-expanded", "true");
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Automne", "Printemps", "Hiver"]);
    // Une accomplie garde sa date en jj/mm, jamais « il y a ».
    expect(within(screen.getByRole("region", { name: "Automne" })).getByText("03/10")).toBeInTheDocument();
  });

  it("la préférence retenue déplie les listes terminées dès l'arrivée", async () => {
    const donnees = structuredClone(BASE);
    donnees.todoset!.listes_terminees_affichees = true;
    stub({ donnees });
    renderPage();
    expect(await screen.findByRole("button", { name: "Masquer la liste terminée" })).toHaveAttribute("aria-expanded", "true");
    expect(screen.getByRole("region", { name: "Hiver" })).toBeInTheDocument();
  });

  it("commentaires et notes se disent aux lecteurs d'écran", async () => {
    const donnees = structuredClone(BASE);
    donnees.todoset!.listes[0]!.taches[1] = tache(22, "Pailler les buttes", { commentaires: 3, notes: true });
    stub({ donnees });
    renderPage();
    const printemps = await screen.findByRole("region", { name: "Printemps" });
    expect(within(printemps).getByText("3 commentaires")).toBeInTheDocument();
    expect(within(printemps).getByRole("img", { name: "A des notes" })).toBeInTheDocument();
  });

  it("un projet archivé qui n'est pas en lecture seule garde ses cases et ses ajouts", async () => {
    const archive = structuredClone(BASE);
    archive.projet.archived = true;
    stub({ donnees: archive });
    renderPage();
    expect(await screen.findByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByText("Lecture seule")).not.toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Tailler les pommiers" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" })).toBeInTheDocument();
  });

  it("sans tâche libre, pas de section vide : seul le bouton d'ajout reste", async () => {
    const donnees = structuredClone(BASE);
    donnees.todoset!.libres = { list_id: null, taches: [], terminees: [] };
    stub({ donnees });
    renderPage();
    await screen.findByRole("region", { name: "Printemps" });
    expect(screen.queryByRole("region", { name: "Tâches libres" })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ajouter une tâche dans les tâches libres" })).toBeInTheDocument();
  });

  it("projet en lecture seule : ni case active, ni ajout", async () => {
    const lecture = structuredClone(BASE);
    lecture.projet.read_only = true;
    stub({ donnees: lecture });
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
    const serie = structuredClone(BASE);
    serie.todoset!.listes[0]!.taches.push(
      tache(26, "Arroser chaque semaine", { completable: false, recurrence: { role: "series", label: "Chaque semaine", series_id: null } }),
      tache(27, "Arroser (cette semaine)", { recurrence: { role: "instance", label: "Chaque semaine", series_id: 26 } }),
    );
    stub({ donnees: serie });
    renderPage();
    await screen.findByRole("region", { name: "Printemps" });
    expect(screen.queryByRole("checkbox", { name: "Arroser chaque semaine" })).not.toBeInTheDocument();
    expect(screen.getByRole("img", { name: "Chaque semaine" })).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Arroser (cette semaine)" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir la série (Chaque semaine)" })).toHaveAttribute("href", "/projects/7/todos/26");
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
    expect(screen.getByRole("link", { name: "Voir mes projets" })).toHaveAttribute("href", "/projects");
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
    expect(await screen.findByText("Pas encore de tâche")).toBeInTheDocument();
    // Le bouton de l'état vide ouvre le formulaire ; « Annuler » lui rend le focus.
    fireEvent.click(screen.getByRole("button", { name: "Nouvelle liste" }));
    fireEvent.click(within(screen.getByRole("form", { name: "Nouvelle liste" })).getByRole("button", { name: "Annuler" }));
    expect(screen.getByRole("button", { name: "Nouvelle liste" })).toHaveFocus();
    expect(screen.getByRole("button", { name: "Ajouter une tâche dans les tâches libres" })).toBeInTheDocument();
  });


  describe("gestes de la v1 portés (insérer, archiver un groupe, retenir les listes terminées)", () => {
    it("insérer une tâche sous une tâche : le formulaire s'ouvre sous la ligne, envoie apres, la nouvelle prend sa place et le focus", async () => {
      const { appels } = stub();
      renderPage();
      const bouton = await screen.findByRole("button", { name: `Insérer une tâche sous «${nb}Tailler les pommiers${nb}»` });
      expect(bouton.className).toContain("h-11");
      fireEvent.click(bouton);
      const champ = screen.getByRole("textbox", { name: `Nouvelle tâche dans sous «${nb}Tailler les pommiers${nb}»` });
      expect(document.activeElement).toBe(champ);
      expect(champ.closest("li")).toBe(bouton.closest("li"));
      fireEvent.change(champ, { target: { value: "Ramasser les branches" } });
      fireEvent.submit(champ);
      await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todolists/200/todos"))?.body).toEqual({ title: "Ramasser les branches", apres: 21 }));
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
      const { appels } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: `Insérer une tâche sous «${nb}Semer les fèves${nb}»` }));
      const champ = screen.getByRole("textbox", { name: /sous/ });
      fireEvent.change(champ, { target: { value: "Semer les pois" } });
      fireEvent.submit(champ);
      await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todolists/210/todos"))?.body).toEqual({ title: "Semer les pois", apres: 24 }));
      expect(screen.queryByRole("button", { name: /Insérer une tâche sous .*Nettoyer les outils/ })).toBeNull();
      cleanup();
      stub({ donnees: { ...structuredClone(BASE), projet: { ...BASE.projet, read_only: true } } });
      renderPage();
      await screen.findByRole("region", { name: "Printemps" });
      expect(screen.queryByRole("button", { name: /Insérer une tâche/ })).toBeNull();
    });

    it("archiver un groupe, depuis son menu : POST /recordings/:id/archive, annoncé, le focus va au titre de la liste", async () => {
      const { appels } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(within(screen.getByRole("menu", { name: "Actions du groupe Semis" })).getByRole("menuitem", { name: "Archiver le groupe" }));
      await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/210/archive"))).toMatchObject({ method: "POST", hub: "2" }));
      await waitFor(() => expect(screen.queryByRole("heading", { name: "Semis" })).toBeNull());
      await waitFor(() => expect(document.activeElement).toBe(document.getElementById("liste-200")));
      await waitFor(() => expect(screen.getAllByRole("status").some((r) => r.textContent === "Groupe « Semis » archivé.")).toBe(true));
    });

    it("archiver un groupe refusé : annoncé, le groupe reste", async () => {
      stub({ echecEcriture: true });
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Archiver le groupe" }));
      await waitFor(() => expect(screen.getAllByRole("status").some((r) => r.textContent === "Le groupe « Semis » n'a pas pu être archivé.")).toBe(true));
      expect(screen.getByRole("heading", { name: "Semis" })).toBeInTheDocument();
    });

    it("« Afficher les listes terminées » est retenu pour la personne : PATCH …/todoset, dans le hub du projet", async () => {
      const { appels } = stub();
      renderPage();
      const bascule = await screen.findByRole("button", { name: "Afficher la liste terminée" });
      expect(bascule.className).toContain("min-h-11");
      fireEvent.click(bascule);
      await waitFor(() => expect(appels.find((a) => a.method === "PATCH" && a.url.endsWith("/my/projects/7/todoset"))).toMatchObject({ hub: "2", body: { listes_terminees_affichees: true } }));
      expect(await screen.findByRole("button", { name: "Masquer la liste terminée" })).toHaveAttribute("aria-expanded", "true");
      expect(screen.getByRole("region", { name: "Hiver" })).toBeInTheDocument();
      fireEvent.click(screen.getByRole("button", { name: "Masquer la liste terminée" }));
      await waitFor(() => expect(appels.filter((a) => a.method === "PATCH" && a.url.endsWith("/my/projects/7/todoset")).map((a) => (a.body as { listes_terminees_affichees: boolean }).listes_terminees_affichees)).toEqual([true, false]));
      await waitFor(() => expect(screen.queryByRole("region", { name: "Hiver" })).toBeNull());
    });

    it("si le choix n'a pas pu être retenu, la vue revient en arrière et le dit sur le bouton, qui garde le focus", async () => {
      stub({ echecEcriture: true });
      renderPage();
      const bascule = await screen.findByRole("button", { name: "Afficher la liste terminée" });
      bascule.focus();
      fireEvent.click(bascule);
      const alerte = await screen.findByText("Ton choix n'a pas pu être retenu. Réessaie.");
      expect(alerte).toHaveAttribute("role", "alert");
      expect(bascule.getAttribute("aria-describedby")).toBe(alerte.id);
      expect(bascule).toHaveAttribute("aria-expanded", "false");
      expect(screen.queryByRole("region", { name: "Hiver" })).toBeNull();
      expect(document.activeElement).toBe(bascule);
    });
    it("en prise d'identité, le choix n'est pas retenu mais la vue bascule quand même, sans alerte", async () => {
      stub({ priseIdentite: true });
      renderPage();
      const bascule = await screen.findByRole("button", { name: "Afficher la liste terminée" });
      fireEvent.click(bascule);
      expect(await screen.findByRole("region", { name: "Hiver" })).toBeInTheDocument();
      await waitFor(() => expect(screen.getByRole("button", { name: "Masquer la liste terminée" })).toHaveAttribute("aria-expanded", "true"));
      await new Promise((r) => setTimeout(r, 20));
      expect(screen.queryByText("Ton choix n'a pas pu être retenu. Réessaie.")).toBeNull();
      expect(screen.getByRole("region", { name: "Hiver" })).toBeInTheDocument();
    });
  });

  describe("organiser l'outil", () => {
    async function menuListe(nom: string) {
      const bouton = await screen.findByRole("button", { name: `Actions de la liste ${nom}` });
      fireEvent.click(bouton);
      const menu = await screen.findByRole("menu", { name: `Actions de la liste ${nom}` });
      return { bouton, menu };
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
      const { menu } = await menuListe("Printemps");
      expect(within(menu).getByRole("menuitem", { name: "Déplacer ou copier la liste Printemps" })).toHaveAttribute(
        "href",
        "/projects/7/todolists/200#gestes-de-l-element",
      );
      expect(within(menu).getByRole("menuitem", { name: "Ajouter un groupe à la liste Printemps" })).toBeInTheDocument();
      // Une seule liste visible (Hiver terminée repliée) : pas d'ordre, comme BoutonsOrdre.
      expect(within(menu).queryByRole("menuitem", { name: /Monter la liste/ })).not.toBeInTheDocument();
    });

    it("déplacer l'outil : la destination se cherche, est exigée, puis l'outil part et on arrive dans l'autre projet", async () => {
      const { appels } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Déplacer les listes vers un autre projet" }));
      const formulaire = await screen.findByRole("form", { name: "Déplacer les listes vers un autre projet" });
      expect(within(formulaire).getByText(/Les 2 listes de cet outil et leurs tâches partent/)).toBeInTheDocument();
      // Sans choix : l'erreur est rattachée au champ, le focus y va.
      fireEvent.click(within(formulaire).getByRole("button", { name: "Déplacer" }));
      const champ = within(formulaire).getByRole("combobox", { name: "Projet de destination" });
      expect(await within(formulaire).findByText("Choisis le projet de destination.")).toBeInTheDocument();
      expect(champ).toHaveAttribute("aria-invalid", "true");
      await waitFor(() => expect(champ).toHaveFocus());
      // On cherche en tapant.
      fireEvent.change(champ, { target: { value: "verg" } });
      fireEvent.click(await screen.findByRole("option", { name: "Verger de Namur" }));
      expect(screen.queryByRole("option", { name: "Potager collectif" })).not.toBeInTheDocument();
      fireEvent.click(within(formulaire).getByRole("button", { name: "Déplacer" }));
      await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/todosets/100/move"))).toBe(true));
      const move = appels.find((a) => a.url.endsWith("/todosets/100/move"))!;
      expect(move.body).toEqual({ target_project_id: 12 });
      expect(move.hub).toBe("2");
    });

    it("déplacer l'outil refusé : le message est dit, rien ne bouge", async () => {
      stub({ echecEcriture: true });
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Déplacer les listes vers un autre projet" }));
      const formulaire = await screen.findByRole("form", { name: "Déplacer les listes vers un autre projet" });
      const champ = within(formulaire).getByRole("combobox", { name: "Projet de destination" });
      fireEvent.change(champ, { target: { value: "potager" } });
      fireEvent.click(await screen.findByRole("option", { name: "Potager collectif" }));
      fireEvent.click(within(formulaire).getByRole("button", { name: "Déplacer" }));
      expect(await within(formulaire).findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    });

    it("ajouter un groupe : le nom est exigé, le groupe naît dans la liste et son titre prend le focus", async () => {
      const { appels } = stub();
      renderPage();
      await screen.findByRole("heading", { level: 2, name: "Printemps" });
      const { menu } = await menuListe("Printemps");
      fireEvent.click(within(menu).getByRole("menuitem", { name: "Ajouter un groupe à la liste Printemps" }));
      const formulaire = screen.getByRole("form", { name: "Ajouter un groupe à la liste Printemps" });
      const champ = within(formulaire).getByLabelText("Nom du groupe");
      await waitFor(() => expect(champ).toHaveFocus());
      fireEvent.click(within(formulaire).getByRole("button", { name: "Ajouter le groupe" }));
      expect(await within(formulaire).findByRole("alert")).toHaveTextContent("Donne un nom au groupe.");
      expect(champ).toHaveAttribute("aria-invalid", "true");
      expect(champ).toHaveFocus();
      fireEvent.change(champ, { target: { value: "Récoltes" } });
      fireEvent.click(within(formulaire).getByRole("button", { name: "Ajouter le groupe" }));
      await screen.findByRole("heading", { level: 3, name: "Récoltes" });
      await attendreFocus("heading", { name: "Récoltes" });
      const appel = appels.find((a) => a.url.endsWith("/todolists/200/todo_groups"))!;
      expect(appel.body).toEqual({ title: "Récoltes" });
      expect(appel.hub).toBe("2");
    });

    it("renommer un groupe : depuis son menu ou au double clic, Échap annule", async () => {
      const { appels } = stub();
      renderPage();
      await screen.findByRole("heading", { level: 3, name: "Semis" });
      fireEvent.click(screen.getByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Renommer le groupe" }));
      const champ = screen.getByRole("textbox", { name: "Nom du groupe Semis" });
      await waitFor(() => expect(champ).toHaveFocus());
      fireEvent.keyDown(champ, { key: "Escape" });
      await waitFor(() => expect(screen.queryByRole("textbox", { name: "Nom du groupe Semis" })).toBeNull());
      fireEvent.doubleClick(screen.getByText("Semis", { selector: "h3 span" }));
      const champ2 = screen.getByRole("textbox", { name: "Nom du groupe Semis" });
      fireEvent.change(champ2, { target: { value: "Semis sous abri" } });
      fireEvent.keyDown(champ2, { key: "Enter" });
      await screen.findByRole("heading", { level: 3, name: "Semis sous abri" });
      expect(appels.find((a) => a.url.endsWith("/todo_groups/210") && a.method === "PATCH")?.body).toEqual({ title: "Semis sous abri" });
    });

    it("transformer un groupe en liste : POST /todo_groups/:id/promote, la liste apparaît", async () => {
      const { appels } = stub();
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Actions du groupe Semis" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Transformer en liste" }));
      await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todo_groups/210/promote"))).toMatchObject({ method: "POST", hub: "2" }));
      expect(await screen.findByRole("heading", { level: 2, name: "Semis" })).toBeInTheDocument();
      await waitFor(() => expect(screen.getAllByRole("status").some((r) => r.textContent === "Le groupe « Semis » est maintenant une liste.")).toBe(true));
    });

    it("transformer une liste en groupe d'une autre liste : on choisit la liste, elle devient un groupe", async () => {
      const donnees = structuredClone(BASE);
      donnees.todoset!.listes[1]!.terminee = false;
      donnees.todoset!.listes[1]!.taches = [tache(32, "Tailler les arbres nus")];
      const { appels } = stub({ donnees });
      renderPage();
      const hiver = await menuListe("Hiver");
      fireEvent.click(within(hiver.menu).getByRole("menuitem", { name: "Transformer en groupe d'une autre liste" }));
      const formulaire = screen.getByRole("form", { name: "Transformer la liste « Hiver » en groupe d'une autre liste" });
      fireEvent.click(within(formulaire).getByRole("button", { name: "Transformer en groupe" }));
      expect(await within(formulaire).findByRole("alert")).toHaveTextContent("Choisis la liste qui va accueillir ce groupe.");
      const champ = within(formulaire).getByRole("combobox", { name: "Devenir un groupe de la liste" });
      fireEvent.focus(champ);
      fireEvent.change(champ, { target: { value: "Print" } });
      fireEvent.click(await screen.findByRole("option", { name: "Printemps" }));
      fireEvent.click(within(formulaire).getByRole("button", { name: "Transformer en groupe" }));
      await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todolists/300/demote"))?.body).toEqual({ target_todolist_id: 200 }));
      expect(await screen.findByRole("heading", { level: 3, name: "Hiver" })).toBeInTheDocument();
    });

    it("assigner depuis la ligne : le bouton ouvre le choix des personnes, Enregistrer envoie PATCH /todos/:id", async () => {
      const donnees = structuredClone(BASE);
      donnees.todoset!.personnes = [
        { id: 41, name: "Alice Martin" },
        { id: 42, name: "Bruno Leroy" },
      ];
      const { appels } = stub({ donnees });
      renderPage();
      fireEvent.click(await screen.findByRole("button", { name: "Assigner « Pailler les buttes »" }));
      const formulaire = screen.getByRole("form", { name: "Assigner « Pailler les buttes »" });
      const champ = within(formulaire).getByRole("searchbox");
      await waitFor(() => expect(champ).toHaveFocus());
      fireEvent.change(champ, { target: { value: "bru" } });
      fireEvent.click(within(formulaire).getByRole("button", { name: "Ajouter Bruno Leroy" }));
      fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
      await waitFor(() => expect(appels.find((a) => a.url.endsWith("/todos/22") && a.method === "PATCH")?.body).toMatchObject({ assignee_ids: [42] }));
      await waitFor(() => expect(screen.queryByRole("form", { name: "Assigner « Pailler les buttes »" })).toBeNull());
    });

    it("monter et descendre : l'ordre complet est envoyé, annoncé, et le focus reste sur le bouton", async () => {
      const donnees = structuredClone(BASE);
      donnees.todoset!.listes[1]!.terminee = false;
      donnees.todoset!.listes[1]!.taches = [tache(32, "Tailler les arbres nus")];
      donnees.todoset!.listes[1]!.terminees = [];
      const { appels } = stub({ donnees });
      renderPage();
      await screen.findByRole("heading", { level: 2, name: "Hiver" });
      // La première liste ne monte pas : l'item reste là, mais grisé.
      const printemps = await menuListe("Printemps");
      expect(within(printemps.menu).getByRole("menuitem", { name: "Monter la liste Printemps" })).toHaveAttribute("aria-disabled", "true");
      fireEvent.keyDown(printemps.menu, { key: "Escape" });
      const hiver = await menuListe("Hiver");
      fireEvent.click(within(hiver.menu).getByRole("menuitem", { name: "Monter la liste Hiver" }));
      await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todosets/100/todolists/reorder"))).toBe(true));
      expect(appels.find((a) => a.url.endsWith("/todolists/reorder"))?.body).toEqual({
        order: [
          { id: 300, position: 0 },
          { id: 200, position: 1 },
        ],
      });
      const titres = async () => (await screen.findAllByRole("heading", { level: 2 })).map((h) => h.textContent).filter((t) => t === "Hiver" || t === "Printemps");
      await waitFor(async () => expect(await titres()).toEqual(["Hiver", "Printemps"]));
      expect(await screen.findByText("Liste « Hiver » déplacée : 1 sur 2.")).toBeInTheDocument();
      await waitFor(() => expect(screen.getByRole("menuitem", { name: "Monter la liste Hiver" })).toHaveFocus());
    });

    it("l'ordre des groupes passe par la liste", async () => {
      const donnees = structuredClone(BASE);
      donnees.todoset!.listes[0]!.groupes.push({ id: 211, title: "Plantations", taches: [] });
      const { appels } = stub({ donnees });
      renderPage();
      await screen.findByRole("heading", { level: 3, name: "Plantations" });
      fireEvent.click(screen.getByRole("button", { name: "Actions du groupe Plantations" }));
      fireEvent.click(screen.getByRole("menuitem", { name: "Monter" }));
      await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todolists/200/todo_groups/reorder"))).toBe(true));
      expect(appels.find((a) => a.url.endsWith("/todo_groups/reorder"))?.body).toEqual({
        order: [
          { id: 211, position: 0 },
          { id: 210, position: 1 },
        ],
      });
    });

    it("lecture seule : aucun geste d'organisation", async () => {
      const donnees = structuredClone(BASE);
      donnees.projet.read_only = true;
      donnees.todoset!.destinations = [];
      stub({ donnees });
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
