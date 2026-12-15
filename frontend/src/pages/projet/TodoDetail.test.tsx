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

const DONNEES: ProjectTodo = {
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

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub(depart: ProjectTodo | number = DONNEES, { refus }: { refus?: { status: number; code: string } } = {}) {
  const appels: Appel[] = [];
  const etat = typeof depart === "number" ? null : structuredClone(depart);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method, body: init.body ? JSON.parse(init.body as string) : undefined, hub: headers["X-Hub-Id"] });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (method !== "GET" && refus) return json({ error: { code: refus.code } }, refus.status);
      if (url.endsWith("/destinations")) return json({ destinations: DESTINATIONS });
      if (url.includes("/todosets") || url.includes("/my/projects/7/todos?") || url.endsWith("/my/projects/7/tasks")) return json({});
      if (!etat) return json({ error: { code: "not_found" } }, depart as number);
      if (url.match(/\/todos\/\d+$/) && method === "PATCH") {
        const corps = JSON.parse(init.body as string);
        const cible = Number(url.split("/").pop());
        if (cible === etat.todo.id) {
          if (corps.title) etat.todo.title = corps.title;
          if ("completed" in corps) etat.todo.completed = corps.completed;
          if (corps.assignee_ids) etat.todo.assignees = etat.people.filter((p) => corps.assignee_ids.includes(p.id));
        } else {
          const s = etat.subtasks.find((x) => x.id === cible)!;
          s.completed = corps.completed;
        }
        return json(corps.assignee_ids?.includes(TOM.id) ? { absent_assignees: [{ id: 4, name: "Tom Dupont", back_on: "2026-12-10" }] } : {});
      }
      if (url.endsWith("/subtasks") && method === "POST") {
        etat.subtasks.push({ id: 112, title: JSON.parse(init.body as string).title, completed: false, due_on: null, assignees: [] });
        return json({ id: 112 }, 201);
      }
      const geste = url.match(/\/recordings\/101\/(archive|restore|up_next)$/);
      if (geste) {
        if (geste[1] === "archive") etat.todo.status = "archived";
        else if (geste[1] === "restore") etat.todo.status = "active";
        else if (etat.todo.up_next) etat.todo.up_next.on = method === "POST";
        return json({}, method === "POST" ? 201 : 200);
      }
      if (url.endsWith("/todos/101/nest")) {
        const hote = etat.todo.nest_hosts.find((h) => h.id === JSON.parse(init.body as string).host_id)!;
        etat.parent_todo = hote;
        etat.todo.nest_hosts = [];
        return json({});
      }
      if (url.endsWith("/move")) return json({ id: 101 });
      if (method === "DELETE" && url.endsWith("/recordings/101")) return Promise.resolve(new Response(null, { status: 204 }));
      if (url.endsWith("/my/projects/7/todos/101")) return json({ project_todo: structuredClone(etat) });
      if (url.endsWith("/my/projects/8/todos/101"))
        return json({
          project_todo: { ...structuredClone(etat), project: { ...etat.project, id: 8, name: "Verger de Namur" }, list: { id: 81, title: "Greffes" } },
        });
      return json({});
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

const annonce = (texte: string) => waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === texte)).toBe(true));

async function ouvrirMenu() {
  const bouton = await screen.findByRole("button", { name: "Plus d'actions" });
  fireEvent.click(bouton);
  const menu = await screen.findByRole("menu", { name: "Plus d'actions" });
  return { bouton, menu };
}

describe("Page d'une tâche", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("les gestes d'organisation sont derrière ··· en haut à droite, pas en ligne toujours visible", async () => {
    stub();
    renderPage("/projets/7/todos/101");
    await screen.findByRole("button", { name: "Plus d'actions" });
    for (const nom of ["Déplacer", "Copier", "Ranger sous une tâche…", "Mettre dans les tâches prioritaires", "Archiver", "Mettre à la corbeille"]) {
      expect(screen.queryByRole("button", { name: nom })).toBeNull();
      expect(screen.queryByRole("menuitem", { name: nom })).toBeNull();
    }
    const { menu } = await ouvrirMenu();
    expect(within(menu).getByRole("menuitem", { name: "Déplacer" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Copier" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Ranger sous une tâche…" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Mettre dans les tâches prioritaires" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Archiver" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Mettre à la corbeille" })).toBeInTheDocument();
  });

  it("lien direct #comment-<id> (LienV2) : défilement et focus sur le commentaire de la tâche", async () => {
    const defile = vi.fn();
    Element.prototype.scrollIntoView = defile;
    stub();
    renderPage("/projets/7/todos/101#comment-201");
    await waitFor(() => expect(document.activeElement?.id).toBe("comment-201"));
    expect(defile).toHaveBeenCalledTimes(1);
  });

  it("clore les commentaires s'offre sur la tâche ; un fil clos ne montre plus le formulaire", async () => {
    stub();
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByRole("button", { name: "Clore les commentaires" })).toBeInTheDocument();
    cleanup();
    stub({ ...DONNEES, comments_closed: true });
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByRole("button", { name: "Rouvrir les commentaires" })).toBeInTheDocument();
    expect(screen.getByText("Les commentaires sont clos.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Commenter" })).toBeNull();
  });

  it("montre la tâche : titre, fil d'Ariane, assignées, notes, sous-tâches, commentaires", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(appels.some((a) => a.url.endsWith("/api/v1/my/projects/7/todos/101"))).toBe(true);
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: /Tâches/ })).toHaveAttribute("href", "/projets/7/taches");
    expect(ariane).toHaveTextContent(/Forêt comestible d'Erpent · Plantation/);
    // La liste mène à sa page v2.
    expect(within(ariane).getByRole("link", { name: "Plantation" })).toHaveAttribute("href", "/projets/7/todolists/71");
    expect(screen.getByRole("button", { name: "Marquer comme accomplie" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByText("la pépinière").tagName).toBe("STRONG");

    const sous = screen.getByRole("region", { name: /Sous-tâches/ });
    expect(within(sous).getByRole("checkbox", { name: "Faire la liste" })).toHaveAttribute("aria-checked", "true");
    expect(within(sous).getByRole("link", { name: "Faire la liste" })).toHaveAttribute("href", "/projets/7/todos/111");

    const fil = screen.getByRole("region", { name: "Commentaires" });
    expect(within(fil).getByText("demain").tagName).toBe("EM");
    expect(screen.getByText("1 personne sera prévenue quand quelqu'un commentera.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });

  it("à l'impression : le fil d'Ariane et les boutons de modification ne sortent pas", async () => {
    stub();
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByRole("navigation", { name: "Fil d'Ariane" })).toHaveClass("print:hidden");
    expect(screen.getByRole("button", { name: "Modifier le libellé" })).toHaveClass("print:hidden");
  });

  it("accomplir puis rouvrir passe par PATCH /todos/:id dans le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    fireEvent.click(await screen.findByRole("button", { name: "Marquer comme accomplie" }));
    await annonce("Tâche accomplie.");
    const envoi = appels.find((a) => a.method === "PATCH")!;
    expect(envoi.url).toMatch(/\/api\/v1\/todos\/101$/);
    expect(envoi.hub).toBe("3");
    expect(envoi.body).toEqual({ completed: true });
    const bouton = await screen.findByRole("button", { name: "Tâche accomplie" });
    expect(bouton).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(bouton);
    await annonce("Tâche rouverte.");
  });

  it("renommer : un titre vide est refusé, puis le titre enregistré reprend le focus", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier le libellé" }));
    const champ = screen.getByLabelText("Titre de la tâche");
    fireEvent.change(champ, { target: { value: "   " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Le titre ne peut pas être vide.");
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(champ, { target: { value: "Commander les plants racines nues" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const titre = await screen.findByRole("heading", { level: 1, name: "Commander les plants racines nues" });
    await waitFor(() => expect(document.activeElement).toBe(titre));
    expect(appels.find((a) => a.method === "PATCH")!.body).toEqual({ title: "Commander les plants racines nues" });
  });

  it("double-clic sur le titre : édition inline, enregistrement au blur", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    const titre = await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    fireEvent.doubleClick(titre);
    const champ = screen.getByLabelText("Titre de la tâche");
    expect(champ).toHaveFocus();
    fireEvent.change(champ, { target: { value: "Commander les plants racines nues" } });
    fireEvent.blur(champ);
    const nouveau = await screen.findByRole("heading", { level: 1, name: "Commander les plants racines nues" });
    await waitFor(() => expect(document.activeElement).toBe(nouveau));
    expect(appels.find((a) => a.method === "PATCH")!.body).toEqual({ title: "Commander les plants racines nues" });
  });

  it("assigner avec le sélecteur cherchable et dire qui est absent", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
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
    expect(appels.find((a) => a.method === "PATCH")!.body).toEqual({ assignee_ids: [2, 4] });
    // Focus comes back to the field's button, never left on <body>.
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Modifier : Assignée à" })));
  });

  it("ajouter une sous-tâche, puis la cocher par son propre PATCH", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    const champ = await screen.findByLabelText("Nouvelle sous-tâche");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    const premiere = screen.getByRole("alert");
    expect(premiere).toHaveTextContent("Écris le titre de la sous-tâche.");
    // The same refusal again is a new alert, so it is read again.
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Écris le titre de la sous-tâche.");
    expect(screen.getByRole("alert")).not.toBe(premiere);
    fireEvent.change(champ, { target: { value: "Appeler la pépinière" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await annonce("Sous-tâche « Appeler la pépinière » ajoutée.");
    const ajout = appels.find((a) => a.url.endsWith("/recordings/101/subtasks"))!;
    expect(ajout).toMatchObject({ method: "POST", hub: "3", body: { title: "Appeler la pépinière" } });
    expect(champ).toHaveValue("");

    fireEvent.click(await screen.findByRole("checkbox", { name: "Appeler la pépinière" }));
    await annonce("« Appeler la pépinière » accomplie.");
    expect(appels.find((a) => a.method === "PATCH")!.url).toMatch(/\/todos\/112$/);
  });

  it("déplacer vers un autre projet : la page suit la tâche", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/todos/101");
    const { menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Déplacer" }));
    const liste = await screen.findByLabelText("Déplacer vers");
    expect(within(liste).getByRole("group", { name: "Verger de Namur" })).toBeInTheDocument();
    fireEvent.click(within(liste.closest("form")!).getByRole("button", { name: "Déplacer" }));
    const refus = screen.getByRole("alert");
    expect(refus).toHaveTextContent("Choisis une liste.");
    expect(liste).toHaveAttribute("aria-invalid", "true");
    expect(liste.getAttribute("aria-describedby")).toBe(refus.id);
    fireEvent.change(liste, { target: { value: "81" } });
    fireEvent.click(within(liste.closest("form")!).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/8/todos/101"));
    await annonce("Tâche déplacée dans Greffes (Verger de Namur).");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1, name: "Commander les plants" })));
    expect(appels.find((a) => a.url.endsWith("/recordings/101/move"))).toMatchObject({ method: "PATCH", hub: "3", body: { destination_parent_id: 81 } });
  });

  it("mettre à la corbeille demande confirmation, puis renvoie à l'onglet Tâches", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/todos/101");
    const { menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre à la corbeille" }));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/taches"));
    await annonce("« Commander les plants » est à la corbeille.");
    expect(appels.find((a) => a.method === "DELETE")).toMatchObject({ hub: "3" });
    expect(appels.find((a) => a.method === "DELETE")!.url).toMatch(/\/recordings\/101$/);
  });

  it("archiver puis restaurer la tâche (v1 « Archiver » du menu ···) : POST dans le hub du projet, annoncé, le focus revient au ···", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    let { bouton, menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Archiver" }));
    await annonce("« Commander les plants » est archivée.");
    expect(appels.find((a) => a.method === "POST" && a.url.endsWith("/recordings/101/archive"))).toMatchObject({ hub: "3" });
    expect(screen.getByText("Archivée")).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(bouton));
    ({ bouton, menu } = await ouvrirMenu());
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Restaurer" }));
    await annonce("« Commander les plants » est restaurée.");
    expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/recordings/101/restore"))).toBe(true);
    await waitFor(() => expect(document.activeElement).toBe(bouton));
  });

  it("un archivage refusé est dit sur le ···, qui reprend le focus", async () => {
    stub(DONNEES, { refus: { status: 403, code: "read_only_project" } });
    renderPage("/projets/7/todos/101");
    const { bouton, menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Archiver" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    await waitFor(() => expect(document.activeElement).toBe(bouton));
    expect(bouton).toHaveAttribute("aria-describedby", alerte.id);
  });

  it("tâche prioritaire : mettre puis retirer (POST puis DELETE /recordings/:id/up_next), le focus revient au ···", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    let { bouton, menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre dans les tâches prioritaires" }));
    await annonce("Tâche mise dans les tâches prioritaires.");
    expect(appels.find((a) => a.url.endsWith("/recordings/101/up_next"))).toMatchObject({ method: "POST", hub: "3" });
    await waitFor(() => expect(document.activeElement).toBe(bouton));
    ({ bouton, menu } = await ouvrirMenu());
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Retirer des tâches prioritaires" }));
    await annonce("Tâche retirée des tâches prioritaires.");
    expect(appels.filter((a) => a.url.endsWith("/recordings/101/up_next")).map((a) => a.method)).toEqual(["POST", "DELETE"]);
    await waitFor(() => expect(document.activeElement).toBe(bouton));
    ({ menu } = await ouvrirMenu());
    expect(within(menu).getByRole("menuitem", { name: "Mettre dans les tâches prioritaires" })).toBeInTheDocument();
  });

  it("tâche prioritaire absente d'une tâche cochée, d'une série ou en lecture seule (l'API ne l'offre pas)", async () => {
    stub({ ...DONNEES, todo: { ...DONNEES.todo, up_next: null } });
    renderPage("/projets/7/todos/101");
    const { menu } = await ouvrirMenu();
    expect(within(menu).getByRole("menuitem", { name: "Déplacer" })).toBeInTheDocument();
    expect(within(menu).queryByRole("menuitem", { name: /tâches prioritaires/ })).toBeNull();
  });

  it("ranger sous une tâche : liste cherchable des voisines, choix exigé, POST /todos/:id/nest, le focus revient au titre", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    const { menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Ranger sous une tâche…" }));
    const formulaire = screen.getByTestId("todo-nest-form");
    const champ = within(formulaire).getByRole("combobox", { name: "Ranger sous" });
    await waitFor(() => expect(document.activeElement).toBe(champ));
    // Sans choix : refus attaché au champ, focus au champ, rien d'envoyé.
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ranger" }));
    const alerte = await within(formulaire).findByRole("alert");
    expect(alerte).toHaveTextContent("Choisis une tâche.");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ.getAttribute("aria-describedby")).toContain(alerte.id);
    expect(document.activeElement).toBe(champ);
    expect(appels.some((a) => a.url.endsWith("/nest"))).toBe(false);
    // La liste se cherche : « essences » ne garde qu'une voisine.
    fireEvent.change(champ, { target: { value: "essences" } });
    expect(screen.queryByRole("option", { name: "Préparer le sol" })).toBeNull();
    fireEvent.click(screen.getByRole("option", { name: "Choisir les essences" }));
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ranger" }));
    await annonce("« Commander les plants » est rangée sous « Choisir les essences ».");
    expect(appels.find((a) => a.url.endsWith("/todos/101/nest"))).toMatchObject({ method: "POST", hub: "3", body: { host_id: 103 } });
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Commander les plants" })).toBe(document.activeElement));
    const ouvert = await ouvrirMenu();
    expect(within(ouvert.menu).queryByRole("menuitem", { name: "Ranger sous une tâche…" })).toBeNull();
    expect(screen.getByRole("link", { name: "Choisir les essences" })).toHaveAttribute("href", "/projets/7/todos/103");
  });

  it("ranger sous une tâche : refus du modèle dit sur le champ ; geste absent sans voisine possible", async () => {
    stub(DONNEES, { refus: { status: 422, code: "nest_refused" } });
    renderPage("/projets/7/todos/101");
    let { menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Ranger sous une tâche…" }));
    const formulaire = screen.getByTestId("todo-nest-form");
    const champ = within(formulaire).getByRole("combobox", { name: "Ranger sous" });
    fireEvent.click(champ);
    fireEvent.click(screen.getByRole("option", { name: "Préparer le sol" }));
    fireEvent.click(within(formulaire).getByRole("button", { name: "Ranger" }));
    const alerte = await within(formulaire).findByRole("alert");
    expect(alerte).toHaveTextContent("La tâche n'a pas pu être rangée.");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(document.activeElement).toBe(champ));
    cleanup();
    stub({ ...DONNEES, todo: { ...DONNEES.todo, nest_hosts: [] } });
    renderPage("/projets/7/todos/101");
    ({ menu } = await ouvrirMenu());
    expect(within(menu).queryByRole("menuitem", { name: "Ranger sous une tâche…" })).toBeNull();
  });

  it("ouverte depuis Academy › Tâches (?depuis=academy) : le fil, la liste, la sous-tâche et la corbeille gardent l'origine", async () => {
    const appels = stub({ ...DONNEES, parent_todo: { id: 90, title: "Préparer le terrain" } });
    const router = renderPage("/projets/7/todos/101?depuis=academy");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy › Tâches" })).toHaveAttribute("href", "/academy/taches");
    expect(within(ariane).getByRole("link", { name: "Plantation" })).toHaveAttribute("href", "/projets/7/todolists/71?depuis=academy");
    expect(screen.getByRole("link", { name: "Préparer le terrain" })).toHaveAttribute("href", "/projets/7/todos/90?depuis=academy");
    const { menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre à la corbeille" }));
    fireEvent.click(await screen.findByRole("button", { name: "Mettre à la corbeille" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/taches"));
    expect(appels.some((a) => a.method === "DELETE")).toBe(true);
  });

  it("une valeur de `depuis` autre que « academy » est ignorée : le fil reste celui du projet", async () => {
    stub();
    renderPage("/projets/7/todos/101?depuis=//exemple.org");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: /Tâches/ })).toHaveAttribute("href", "/projets/7/taches");
    expect(within(ariane).getByRole("link", { name: "Plantation" })).toHaveAttribute("href", "/projets/7/todolists/71");
  });

  it("en lecture seule : aucun geste d'écriture", async () => {
    stub({ ...DONNEES, project: { ...DONNEES.project, writable: false }, people: [], todo: { ...DONNEES.todo, up_next: null, nest_hosts: [] } });
    renderPage("/projets/7/todos/101");
    const titre = await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByText("Tâche à faire")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Plus d'actions" })).toBeNull();
    for (const nom of ["Modifier le libellé", "Déplacer", "Mettre à la corbeille", "Suivre cette tâche", "Ajouter", "Archiver", "Restaurer", "Ranger sous une tâche…", /tâches prioritaires/]) {
      expect(screen.queryByRole("button", { name: nom })).toBeNull();
    }
    expect(screen.queryByLabelText("Nouvelle sous-tâche")).toBeNull();
    fireEvent.doubleClick(titre);
    expect(screen.queryByLabelText("Titre de la tâche")).toBeNull();
  });

  it("une série ne se coche pas : elle montre sa règle", async () => {
    stub({ ...DONNEES, todo: { ...DONNEES.todo, recurrence: { role: "series", label: "Chaque lundi", series: null, instances: [] } } });
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.queryByRole("button", { name: "Marquer comme accomplie" })).toBeNull();
    expect(screen.getAllByText("Chaque lundi").length).toBeGreaterThan(0);
    expect(document.body.textContent).not.toContain("dans l'ancienne version.");
  });

  it("changer la règle de répétition : le choix et la date de fin partent dans PATCH /todos/:id, annoncés, le focus revient au bouton", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    expect(await screen.findByTestId("todo-repeat-current")).toHaveTextContent("Ne se répète pas");
    fireEvent.click(screen.getByRole("button", { name: "Répéter cette tâche" }));
    const regle = screen.getByLabelText("Répéter");
    await waitFor(() => expect(regle).toHaveFocus());
    expect(within(regle).getAllByRole("option").map((o) => o.textContent)).toEqual(["Ne pas répéter", "Tous les jours", "Toutes les semaines"]);
    expect(screen.queryByLabelText("Jusqu'au (facultatif)")).toBeNull();
    fireEvent.change(regle, { target: { value: "weekly" } });
    fireEvent.change(screen.getByLabelText("Jusqu'au (facultatif)"), { target: { value: "2027-06-30" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await annonce("Répétition : toutes les semaines, jusqu'au mercredi 30 juin.");
    expect(appels.find((a) => a.method === "PATCH")!.body).toEqual({ recurrence: "weekly", recurrence_until: "2027-06-30" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Répéter cette tâche" })).toHaveFocus());
  });

  it("arrêter la série : « Ne pas répéter » part avec une fin vide ; Échap annule sans écrire", async () => {
    const appels = stub({
      ...DONNEES,
      todo: {
        ...DONNEES.todo,
        recurrence: { role: "series", label: "Toutes les semaines", series: null, instances: [] },
        repeat: { rule: "weekly", until: "2027-06-30", options: OPTIONS },
      },
    });
    renderPage("/projets/7/todos/101");
    expect(await screen.findByTestId("todo-repeat-current")).toHaveTextContent("Toutes les semaines, jusqu'au mercredi 30 juin");
    fireEvent.click(screen.getByRole("button", { name: /Modifier la répétition/ }));
    const regle = screen.getByLabelText("Répéter");
    expect(regle).toHaveValue("weekly");
    fireEvent.keyDown(regle, { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: /Modifier la répétition/ })).toHaveFocus());
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: /Modifier la répétition/ }));
    fireEvent.change(screen.getByLabelText("Répéter"), { target: { value: "none" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await annonce("La tâche ne se répète plus.");
    expect(appels.find((a) => a.method === "PATCH")!.body).toEqual({ recurrence: "none", recurrence_until: "" });
  });

  it("Échap ferme aussi le formulaire de répétition depuis le champ « Jusqu'au »", async () => {
    const appels = stub();
    renderPage("/projets/7/todos/101");
    await screen.findByTestId("todo-repeat-current");
    fireEvent.click(screen.getByRole("button", { name: "Répéter cette tâche" }));
    fireEvent.change(screen.getByLabelText("Répéter"), { target: { value: "weekly" } });
    fireEvent.keyDown(screen.getByLabelText("Jusqu'au (facultatif)"), { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Répéter cette tâche" })).toHaveFocus());
    expect(screen.queryByLabelText("Répéter")).toBeNull();
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("des notes qui ne portent qu'un fichier s'enregistrent telles quelles : jamais envoyées vides", async () => {
    const piece = '<action-text-attachment sgid="sgid-piece-1" content-type="application/pdf" filename="devis.pdf"></action-text-attachment>';
    const appels = stub({ ...DONNEES, todo: { ...DONNEES.todo, notes_source_html: piece } });
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier les notes" }));
    await screen.findByLabelText("Notes de la tâche", { selector: "[contenteditable]" }).catch(() => undefined);
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const notes = (appels.find((a) => a.method === "PATCH")!.body as { notes: string }).notes;
    expect(notes).not.toBe("");
    expect(notes).toContain("action-text-attachment");
    expect(notes).toContain("sgid-piece-1");
  });

  it("sans échéance, sur une occurrence ou en lecture seule : pas de formulaire de répétition ; plus de renvoi vers l'ancienne version pour la règle", async () => {
    stub({ ...DONNEES, todo: { ...DONNEES.todo, repeat: null } });
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.queryByRole("button", { name: "Répéter cette tâche" })).toBeNull();
    expect(screen.queryByTestId("todo-repeat-current")).toBeNull();
  });

  it("des notes avec fichiers se reprennent dans l'éditeur par leur source ; un corps que l'éditeur ne garde pas reste tel quel, sans renvoi v1", async () => {
    stub({ ...DONNEES, todo: { ...DONNEES.todo, notes_editable: false, notes_source_html: null } });
    renderPage("/projets/7/todos/101");
    await screen.findByRole("heading", { level: 1, name: "Commander les plants" });
    expect(screen.getByText(/elles restent telles quelles/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Modifier les notes" })).toBeNull();
    expect(document.body.textContent).not.toContain("elles se modifient dans");
  });

  it("une tâche introuvable le dit et renvoie aux tâches du projet", async () => {
    stub(404);
    renderPage("/projets/7/todos/999");
    await screen.findByRole("heading", { level: 1, name: "Tâche introuvable" });
    expect(screen.getByRole("link", { name: "Voir les tâches du projet" })).toHaveAttribute("href", "/projets/7/taches");
    expect(screen.getByRole("link", { name: "la corbeille du projet" })).toHaveAttribute("href", "/projets/7/corbeille");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });

  it("un refus d'écriture est dit en clair", async () => {
    stub(DONNEES, { refus: { status: 403, code: "read_only_project" } });
    renderPage("/projets/7/todos/101");
    fireEvent.click(await screen.findByRole("button", { name: "Marquer comme accomplie" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
  });
});
