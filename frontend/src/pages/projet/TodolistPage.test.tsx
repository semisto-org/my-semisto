import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectTodolist } from "../../api/projectTodolist";
import type { TacheProjet } from "../../api/projectTodoset";
import { attendreFocus } from "../../test/attentes";

// « attente… » ne finit jamais : un fichier encore en route.
vi.mock("../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn(() => new Promise<string>(() => {})),
}));

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tache = (id: number, title: string, extra: Partial<TacheProjet> = {}): TacheProjet => ({
  id,
  title,
  completed: false,
  due_on: null,
  completable: true,
  recurrence: null,
  assignees: [],
  sous_taches: null,
  commentaires: 0,
  notes: false,
  ...extra,
});

const BASE: ProjectTodolist = {
  date: "2026-12-01",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false, writable: true },
  todoset: { id: 100, title: "Tâches" },
  liste: {
    id: 200,
    title: "Printemps",
    description: "Avant la reprise de végétation.",
    terminee: false,
    status: "active",
    auteur: { id: 5, name: "Julie Exemple" },
    created_at: "2026-11-02T10:00:00Z",
    description_html: "<div>Avant la reprise de <strong>végétation</strong>.</div>",
    taches: [tache(21, "Tailler les pommiers"), tache(22, "Pailler les buttes")],
    groupes: [{ id: 210, title: "Semis", taches: [tache(24, "Semer les fèves")] }],
    terminees: [tache(25, "Nettoyer les outils", { completed: true })],
  },
  fraction: { done: 1, total: 4 },
  commentaires: [],
  commentaires_clos: false,
  boosts: [],
  abonnes: [{ id: 5, name: "Julie Exemple" }],
  abonne: false,
  edit: { description_editable: true, description_source_html: "<div>Avant la reprise de <strong>végétation</strong>.</div>" },
};

type Appel = { url: string; method: string; hub: string | null; body: Record<string, unknown> | undefined };

function stub(options: { donnees?: ProjectTodolist; statut?: number; echecEcriture?: boolean } = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(options.donnees ?? BASE);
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
      if (url.endsWith("/todolists/200") && method === "PATCH") {
        etat.liste.title = body.title;
        if (body.description !== undefined) etat.liste.description_html = body.description;
        return repondre({ id: 200 });
      }
      if (url.endsWith("/recordings/200") && method === "DELETE") return repondre({});
      const archive = url.match(/\/recordings\/200\/(archive|restore)$/);
      if (archive) {
        etat.liste.status = archive[1] === "archive" ? "archived" : "active";
        return repondre({});
      }
      const ajout = url.match(/\/todolists\/(\d+)\/todos$/);
      if (ajout) {
        const bloc = [etat.liste, ...etat.liste.groupes].find((b) => b.id === Number(ajout[1]));
        bloc?.taches.push(tache(900 + appels.length, body.title));
        etat.fraction.total += 1;
        return repondre({}, 201);
      }
      if (url.endsWith("/recordings/200/gestures")) {
        return repondre({
          recording_id: 200, writable: true, movable: true, copyable: true, spotlightable: false, spotlighted: false, unspotlightable: false,
          shareable: false, minutes_only: false, public_link: null, destinations: [], events: [], notified: [],
        });
      }
      const coche = url.match(/\/recordings\/(\d+)$/);
      if (coche && method === "PATCH") {
        const i = etat.liste.taches.findIndex((t) => t.id === Number(coche[1]));
        if (i >= 0 && body.completed) {
          etat.liste.terminees.push({ ...etat.liste.taches.splice(i, 1)[0]!, completed: true });
          etat.fraction.done += 1;
        }
        return repondre({});
      }
      if (url.includes("/my/projects/7/todolists/200")) {
        if (options.statut && options.statut !== 200) return repondre({ error: { code: "not_found" } }, options.statut);
        return repondre({ project_todolist: etat });
      }
      return repondre({ error: { code: "not_found" } }, 404);
    }),
  );
  return { appels };
}

function renderPage(entree = "/projets/7/todolists/200") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Page d'une liste de tâches", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste : titre focalisé, fraction, description, tâches, groupes, accomplies visibles", async () => {
    stub();
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Printemps" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/projets/7/taches");
    expect(screen.getByText("1/4 accomplie")).toBeInTheDocument();
    expect(screen.getByText("végétation", { selector: "strong" })).toBeInTheDocument();
    const taches = screen.getByRole("region", { name: "Tâches de la liste" });
    expect(within(taches).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projets/7/todos/21");
    expect(within(taches).getByRole("heading", { level: 2, name: "Semis" })).toBeInTheDocument();
    // Les accomplies, visibles sans pli comme sur la page v1.
    const accomplies = within(taches).getByRole("region", { name: "Accomplies" });
    expect(within(accomplies).getByRole("link", { name: "Nettoyer les outils" })).toBeVisible();
    expect(screen.getByRole("button", { name: "Suivre cette liste" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
  });

  it("#gestes-de-l-element (lien « Déplacer ou copier » des tâches) : défile jusqu'aux gestes", async () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    stub();
    renderPage("/projets/7/todolists/200#gestes-de-l-element");
    await waitFor(() => expect(defiler).toHaveBeenCalled(), { timeout: 4000 });
    expect(defiler.mock.contexts[0]).toBe(document.getElementById("gestes-de-l-element"));
    expect((defiler.mock.contexts[0] as HTMLElement).tagName).toBe("SECTION");
  });

  it("cocher et ajouter passent par les portes de l'onglet, avec le hub du projet", async () => {
    const { appels } = stub();
    renderPage();
    const taches = await screen.findByRole("region", { name: "Tâches de la liste" });
    fireEvent.click(within(taches).getByRole("checkbox", { name: "Tailler les pommiers" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/recordings/21") && a.method === "PATCH" && a.hub === "2")).toBe(true));
    await waitFor(() => expect(screen.getByText("2/4 accomplies")).toBeInTheDocument());

    fireEvent.click(within(taches).getByRole("button", { name: "Ajouter une tâche dans la liste « Printemps »" }));
    const champ = within(taches).getByRole("textbox", { name: "Nouvelle tâche dans la liste « Printemps »" });
    fireEvent.change(champ, { target: { value: "Récolter les poires" } });
    fireEvent.submit(champ);
    await waitFor(() => expect(within(taches).getByRole("link", { name: "Récolter les poires" })).toBeInTheDocument());
    expect(appels.find((a) => a.url.endsWith("/todolists/200/todos"))).toMatchObject({ method: "POST", hub: "2", body: { title: "Récolter les poires" } });
  });

  it("modifier la liste : nom et description, puis le focus revient au bouton", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    const formulaire = screen.getByRole("form", { name: "Modifier la liste" });
    const nom = within(formulaire).getByRole("textbox", { name: "Nom de la liste" });
    expect(document.activeElement).toBe(nom);
    expect(nom).toHaveValue("Printemps");
    expect(within(formulaire).getByRole("textbox", { name: "Description (facultative)" }).innerHTML).toContain("végétation");

    fireEvent.change(nom, { target: { value: "" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    expect(nom).toHaveAccessibleDescription("Donne un nom à la liste.");

    fireEvent.change(nom, { target: { value: "Printemps 2027" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await attendreFocus("button", { name: "Actions de la liste Printemps 2027" });
    const patch = appels.find((a) => a.url.endsWith("/todolists/200") && a.method === "PATCH");
    expect(patch).toMatchObject({ hub: "2", body: { title: "Printemps 2027" } });
    expect(String(patch?.body?.description)).toContain("végétation");
    expect(screen.getByRole("heading", { level: 1, name: "Printemps 2027" })).toBeInTheDocument();
    expect(await screen.findByText("Liste mise à jour.")).toBeInTheDocument();
  });

  it("un fichier encore en cours d'envoi : rien ne part, le message est sur l'éditeur", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    const formulaire = screen.getByRole("form", { name: "Modifier la liste" });
    fireEvent.change(within(formulaire).getByTestId("joindre-fichier"), { target: { files: [new File(["x"], "attente.png", { type: "image/png" })] } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    const editeur = within(formulaire).getByRole("textbox", { name: "Description (facultative)" });
    expect(editeur).toHaveAccessibleDescription("Un fichier est encore en cours d'envoi : attends qu'il soit joint avant d'enregistrer.");
    expect(editeur).toHaveAttribute("aria-invalid", "true");
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("une description au contenu que l'éditeur ne garde pas ne se reprend pas : seul le nom part", async () => {
    const { appels } = stub({ donnees: { ...BASE, edit: { description_editable: false, description_source_html: null } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    expect(screen.getByText(/La description porte un élément que cet écran ne sait pas garder/)).toBeInTheDocument();
    fireEvent.change(screen.getByRole("textbox", { name: "Nom de la liste" }), { target: { value: "Printemps bis" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/todolists/200") && a.method === "PATCH")).toBe(true));
    expect(appels.find((a) => a.url.endsWith("/todolists/200") && a.method === "PATCH")?.body).toEqual({ title: "Printemps bis" });
  });

  it("Échap ferme l'édition et rend le focus au bouton", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Modifier la liste" }));
    fireEvent.keyDown(screen.getByRole("textbox", { name: "Nom de la liste" }), { key: "Escape" });
    await attendreFocus("button", { name: "Actions de la liste Printemps" });
  });

  it("archiver puis restaurer : la pastille, l'annonce", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Archiver" }));
    await waitFor(() => expect(screen.getByText("Archivée")).toBeInTheDocument());
    expect(appels.some((a) => a.url.endsWith("/recordings/200/archive") && a.method === "POST" && a.hub === "2")).toBe(true);
    expect(await screen.findByText("Liste archivée.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Restaurer" }));
    await waitFor(() => expect(screen.queryByText("Archivée")).not.toBeInTheDocument());
  });

  it("supprimer n'est offert qu'à une liste vide", async () => {
    const { appels } = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    const supprimer = screen.getByRole("menuitem", { name: "Supprimer" });
    expect(supprimer).toHaveAttribute("aria-disabled", "true");
    expect(supprimer).toHaveAccessibleDescription("Possible quand la liste n'a plus aucune tâche.");
    fireEvent.click(supprimer);
    expect(screen.queryByRole("group", { name: /Supprimer la liste/ })).not.toBeInTheDocument();
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
  });

  it("supprimer une liste vide : confirmation, DELETE avec le hub du projet, retour aux tâches", async () => {
    const { appels } = stub({ donnees: { ...BASE, fraction: { done: 0, total: 0 } } });
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    const groupe = await screen.findByRole("group", { name: /Supprimer la liste « Printemps »/ });
    fireEvent.click(within(groupe).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/taches"));
    expect(appels.some((a) => a.url.endsWith("/recordings/200") && a.method === "DELETE" && a.hub === "2")).toBe(true);
  });

  it("ouverte depuis Academy › Tâches (?depuis=academy) : le fil et la corbeille y reviennent, les tâches gardent l'origine", async () => {
    const { appels } = stub({ donnees: { ...BASE, fraction: { done: 0, total: 0 } } });
    const router = renderPage("/projets/7/todolists/200?depuis=academy");
    await attendreFocus("heading", { level: 1, name: "Printemps" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Academy › Tâches" })).toHaveAttribute("href", "/academy/taches");
    const taches = screen.getByRole("region", { name: "Tâches de la liste" });
    expect(within(taches).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projets/7/todos/21?depuis=academy");
    fireEvent.click(screen.getByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    const groupe = await screen.findByRole("group", { name: /Supprimer la liste « Printemps »/ });
    fireEvent.click(within(groupe).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/taches"));
    expect(appels.some((a) => a.url.endsWith("/recordings/200") && a.method === "DELETE")).toBe(true);
  });

  it("une valeur de `depuis` autre que « academy » est ignorée : le fil reste celui du projet", async () => {
    stub();
    renderPage("/projets/7/todolists/200?depuis=https://exemple.org/ailleurs");
    await attendreFocus("heading", { level: 1, name: "Printemps" });
    const ariane = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(ariane).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/projets/7/taches");
    expect(screen.getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projets/7/todos/21");
  });

  it("supprimer puis annuler : rien ne part et le focus revient au menu", async () => {
    const { appels } = stub({ donnees: { ...BASE, fraction: { done: 0, total: 0 } } });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions de la liste Printemps" }));
    fireEvent.click(screen.getByRole("menuitem", { name: "Supprimer" }));
    const groupe = await screen.findByRole("group", { name: /Supprimer la liste « Printemps »/ });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    await attendreFocus("button", { name: "Actions de la liste Printemps" });
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
  });

  it("projet en lecture seule : ni modifier, ni archiver, ni case, ni ajout", async () => {
    stub({ donnees: { ...BASE, projet: { ...BASE.projet, read_only: true, writable: false }, edit: null } });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Printemps" });
    expect(screen.queryByRole("button", { name: "Actions de la liste Printemps" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Suivre cette liste" })).not.toBeInTheDocument();
    expect(screen.queryAllByRole("checkbox")).toHaveLength(0);
    expect(screen.queryByRole("button", { name: /Ajouter une tâche/ })).not.toBeInTheDocument();
  });

  it("introuvable : le titre le dit et prend le focus", async () => {
    stub({ statut: 404 });
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Liste introuvable" });
    expect(screen.getByRole("link", { name: "Voir les tâches du projet" })).toHaveAttribute("href", "/projets/7/taches");
  });
});
