import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ReglagesModeles, ReglagesModelesListes, ReglagesProjets } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { attendreFocus } from "../../test/attentes";

// Les écrans Projets du hub, Modèles de projet et Modèles de liste (C6,
// partie B). Personnes fictives, hub fictif.

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const CADRE = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "hub",
      libelle: "Le hub",
      entrees: [
        { cle: "poles", libelle: "Pôles", url: "/app/hub/settings/poles" },
        { cle: "outils", libelle: "Outils", url: "/app/hub/settings/tools" },
        { cle: "categories_messages", libelle: "Catégories de messages", url: "/app/hub/settings/message-categories" },
        { cle: "types_reunion", libelle: "Types de réunion", url: "/app/hub/settings/meeting-types" },
      ],
    },
  ],
};

const projet = (id: number, nom: string, acces: "all_access" | "invite_only", extra = {}) => ({
  id, nom, page: `/app/projects/${id}`, reglages_url: `/app/projects/${id}/settings`, pole: null, acces,
  membres: [{ id: 1, nom: "Léa Martin", role: "admin" as const }, { id: 2, nom: "Tom Dupont", role: "member" as const }], nova_watch: false, suivi_temps: true, mis_en_avant: false, archivable: true, ...extra,
});
const PROJETS: ReglagesProjets = {
  ...CADRE,
  ouverts: [projet(10, "Verger partagé", "all_access", { pole: "Design" }), projet(11, "QG", "all_access", { mis_en_avant: null, archivable: false })],
  invitation: [projet(12, "Haie nourricière", "invite_only")],
  archives: [{ id: 13, nom: "Ancien chantier", page: "/app/projects/13", pole: null }],
};
const MODELES: ReglagesModeles = {
  ...CADRE,
  modeles: [
    { id: 20, nom: "Plantation type", page: "/app/hub/settings/templates/20", outils: ["Messages", "Tâches"] },
    { id: 21, nom: "Formation type", page: "/app/hub/settings/templates/21", outils: [] },
  ],
  archives: [{ id: 22, nom: "Ancien modèle", page: "/app/hub/settings/templates/22", outils: [] }],
};
const LISTES: ReglagesModelesListes = {
  ...CADRE,
  modeles: [{ id: 30, nom: "Plantation", description: "Les étapes", taches: 2, lignes: "Commander les plants | J-7\nPlanter | J" }],
};

type Appel = { url: string; method: string; body?: unknown };
type Reponses<E> = Record<string, [unknown, number, ((e: E) => void)?]>;

function stub<E>(ecran: string, cle: string, etat: E, { role = "admin", reponses = {} as Reponses<E> } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = reponses[`${method} ${url}`];
      if (r) {
        if (r[1] < 300) r[2]?.(etat);
        return ok(r[0], r[1]);
      }
      if (url === `/api/v1/my/hub/settings/${ecran}`) return ok({ [cle]: etat });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(chemin: string) {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const annonce = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const carte = (nom: string) => screen.getByRole("listitem", { name: nom });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Réglages du hub : Projets du hub", () => {
  it("un membre non admin voit l'accès réservé", async () => {
    stub("projects", "hub_reglages_projets", structuredClone(PROJETS), { role: "member" });
    renderPage("/hub/settings/projects");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("les trois sections, les membres, les réglages ; la recherche filtre", async () => {
    stub("projects", "hub_reglages_projets", structuredClone(PROJETS));
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Verger partagé" });
    expect(screen.getByRole("heading", { level: 2, name: "Ouverts à tout le hub (2)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Sur invitation (1)" })).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 2, name: "Archivés (1)" })).toBeInTheDocument();
    const verger = carte("Verger partagé");
    expect(verger).toHaveTextContent("Pôle : Design");
    expect(within(verger).getByRole("list", { name: "Membres de Verger partagé" })).toHaveTextContent("Léa Martin");
    expect(within(verger).getByRole("button", { name: "Suivi du temps" })).toHaveAttribute("aria-pressed", "true");
    expect(within(carte("QG")).queryByRole("button", { name: /Mis en avant/ })).toBeNull();
    expect(within(carte("QG")).queryByRole("button", { name: /Archiver/ })).toBeNull();
    // Les réglages du projet sont la page React du projet, jamais la v1 (/projects/:id/edit).
    const reglages = within(verger).getByRole("link", { name: "Réglages du projet" });
    expect(reglages.getAttribute("href")).toMatch(/^\/projects\/\d+\/settings$/);
    fireEvent.change(screen.getByLabelText("Chercher un projet"), { target: { value: "haie" } });
    expect(screen.queryByRole("heading", { level: 3, name: "Verger partagé" })).toBeNull();
    expect(screen.getByRole("heading", { level: 3, name: "Haie nourricière" })).toBeInTheDocument();
  });

  it("le rôle d'un membre dans un projet : « Admin du projet » ou « Membre » ; le dernier admin se refuse dans une alerte", async () => {
    const appels = stub("projects", "hub_reglages_projets", structuredClone(PROJETS), {
      reponses: {
        "PATCH /api/v1/my/hub/settings/projects/12/members/2/role": [{}, 200, (e) => (e.invitation[0]!.membres[1]!.role = "admin")],
        "PATCH /api/v1/my/hub/settings/projects/12/members/1/role": [
          { error: { code: "last_project_admin", message: "C'est le dernier admin de ce projet." } },
          422,
        ],
      },
    });
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Haie nourricière" });
    const haie = carte("Haie nourricière");
    const tom = within(haie).getByRole("combobox", { name: "Rôle de Tom Dupont dans Haie nourricière" });
    expect(tom).toHaveValue("member");
    expect(within(tom).getAllByRole("option").map((o) => o.textContent)).toEqual(["Membre", "Admin du projet"]);
    fireEvent.change(tom, { target: { value: "admin" } });
    await waitFor(() => expect(annonce()).toHaveTextContent("Tom Dupont : Admin du projet de « Haie nourricière »."));
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ role: "admin" });
    await waitFor(() => expect(within(carte("Haie nourricière")).getByRole("combobox", { name: "Rôle de Tom Dupont dans Haie nourricière" })).toHaveFocus());

    fireEvent.change(within(carte("Haie nourricière")).getByRole("combobox", { name: "Rôle de Léa Martin dans Haie nourricière" }), { target: { value: "member" } });
    const alert = await within(carte("Haie nourricière")).findByRole("alert");
    expect(alert).toHaveTextContent("Rôle inchangé");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("passer sur invitation : le projet change de section, le focus le suit", async () => {
    const appels = stub("projects", "hub_reglages_projets", structuredClone(PROJETS), {
      reponses: { "PATCH /api/v1/hub_settings/projects/10": [{}, 200, (e) => { const [p] = e.ouverts.splice(0, 1); e.invitation.push({ ...p!, acces: "invite_only" }); }] },
    });
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Verger partagé" });
    fireEvent.click(within(carte("Verger partagé")).getByRole("button", { name: "Passer sur invitation" }));
    await waitFor(() => expect(within(carte("Verger partagé")).getByRole("button", { name: "Ouvrir à tout le hub" })).toHaveFocus());
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ project: { access: "invite_only" } });
    expect(annonce()).toHaveTextContent("« Verger partagé » passe sur invitation.");
  });

  it("archiver se confirme, puis désarchiver ; un refus s'annonce dans une alerte", async () => {
    stub("projects", "hub_reglages_projets", structuredClone(PROJETS), {
      reponses: {
        "POST /api/v1/hub_settings/projects/12/archive": [{}, 200, (e) => { e.invitation = []; e.archives.push({ id: 12, nom: "Haie nourricière", page: "/app/projects/12", pole: null }); }],
        "POST /api/v1/hub_settings/projects/13/unarchive": [{ error: { code: "invalid", messages: ["Refusé."] } }, 422],
      },
    });
    renderPage("/hub/settings/projects");
    await screen.findByRole("heading", { level: 3, name: "Haie nourricière" });
    fireEvent.click(screen.getByRole("button", { name: "Archiver Haie nourricière" }));
    await waitFor(() => expect(screen.getByText(/Archiver « Haie nourricière » \?/)).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Archiver le projet" }));
    await attendreFocus("heading", { level: 2, name: "Sur invitation (0)" });
    expect(screen.getByRole("button", { name: "Désarchiver Haie nourricière" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Désarchiver Ancien chantier" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Pas désarchivé : Refusé.");
    await waitFor(() => expect(alerte).toHaveFocus());
  });
});

describe("Réglages du hub : Modèles de projet", () => {
  it("filtrer, renommer, mettre à la corbeille ; le focus suit", async () => {
    // Une frame peut passer avant le rendu qui rend le bouton : requestAnimationFrame immédiat.
    // Seul un effet post-commit retrouve alors « Renommer ».
    vi.stubGlobal("requestAnimationFrame", (f: FrameRequestCallback) => (f(0), 0));
    const appels = stub("templates", "hub_reglages_modeles", structuredClone(MODELES), {
      reponses: {
        "PATCH /api/v1/hub_settings/templates/20": [{}, 200, (e) => (e.modeles[0]!.nom = "Plantation")],
        "DELETE /api/v1/hub_settings/templates/20": [{}, 204, (e) => e.modeles.splice(0, 1)],
      },
    });
    renderPage("/hub/settings/templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation type" });
    expect(carte("Plantation type")).toHaveTextContent("Outils : Messages, Tâches");
    fireEvent.change(screen.getByLabelText("Filtrer les modèles"), { target: { value: "forma" } });
    expect(screen.queryByRole("heading", { level: 3, name: "Plantation type" })).toBeNull();
    fireEvent.change(screen.getByLabelText("Filtrer les modèles"), { target: { value: "" } });

    fireEvent.click(screen.getByRole("button", { name: "Renommer Plantation type" }));
    const nom = within(carte("Plantation type")).getByLabelText("Nouveau nom");
    await waitFor(() => expect(nom).toHaveFocus());
    fireEvent.change(nom, { target: { value: " " } });
    fireEvent.click(within(carte("Plantation type")).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(nom).toHaveAccessibleDescription("Nom du modèle : à remplir."));
    fireEvent.change(nom, { target: { value: "Plantation" } });
    fireEvent.click(within(carte("Plantation type")).getByRole("button", { name: "Enregistrer" }));
    await attendreFocus("button", { name: "Renommer Plantation" });
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ name: "Plantation" });

    fireEvent.click(screen.getByRole("button", { name: "Mettre Plantation à la corbeille" }));
    await waitFor(() => expect(screen.getByText(/Mettre ce modèle à la corbeille \?/)).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    await attendreFocus("heading", { level: 3, name: "Formation type" });
    expect(annonce()).toHaveTextContent("Il se restaure depuis la corbeille du hub.");
  });

  it("lancer un projet depuis un modèle mène au projet", async () => {
    const appels = stub("templates", "hub_reglages_modeles", structuredClone(MODELES), {
      reponses: { "POST /api/v1/projects/from_template": [{ project: { id: 99 } }, 201] },
    });
    renderPage("/hub/settings/templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation type" });
    const form = screen.getByRole("form", { name: "Lancer un projet depuis Plantation type" });
    fireEvent.change(within(form).getByLabelText("Nom du nouveau projet"), { target: { value: "Verger du Nord" } });
    fireEvent.click(within(form).getByRole("button", { name: "Lancer le projet" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/from_template"))?.body).toEqual({ template_id: 20, name: "Verger du Nord" }));
  });
});

describe("Réglages du hub : Modèles de liste", () => {
  it("les tâches dans l'ordre ; créer, avec le refus du nom vide qui se rejoue", async () => {
    const appels = stub("list-templates", "hub_reglages_modeles_listes", structuredClone(LISTES), {
      reponses: {
        "POST /api/v1/hub_settings/todolist_templates": [
          { todolist_template: { id: 31 } },
          201,
          (e) => e.modeles.push({ id: 31, nom: "Formation", description: "", taches: 1, lignes: "Accueillir" }),
        ],
      },
    });
    renderPage("/hub/settings/list-templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation" });
    expect(within(carte("Plantation")).getByRole("list", { name: "Tâches de Plantation" })).toHaveTextContent("Commander les plants | J-7");
    const section = screen.getByRole("region", { name: "Nouveau modèle de liste" });
    const creer = within(section).getByRole("button", { name: "Créer le modèle" });
    fireEvent.click(creer);
    const nom = within(section).getByLabelText("Nom du modèle");
    await waitFor(() => expect(nom).toHaveFocus());
    const premiere = within(section).getByRole("alert");
    creer.focus();
    fireEvent.click(creer);
    await waitFor(() => expect(nom).toHaveFocus());
    expect(within(section).getByRole("alert")).not.toBe(premiere);
    fireEvent.change(nom, { target: { value: "Formation" } });
    fireEvent.change(within(section).getByLabelText("Les tâches"), { target: { value: "Accueillir" } });
    fireEvent.click(creer);
    await attendreFocus("heading", { level: 3, name: "Formation" });
    expect(appels.find((a) => a.method === "POST")?.body).toEqual({ todolist_template: { name: "Formation", description: "" }, items: "Accueillir" });
  });

  it("modifier puis enregistrer : le focus revient sur « Modifier », après le rendu", async () => {
    vi.stubGlobal("requestAnimationFrame", (f: FrameRequestCallback) => (f(0), 0));
    const appels = stub("list-templates", "hub_reglages_modeles_listes", structuredClone(LISTES), {
      reponses: { "PATCH /api/v1/hub_settings/todolist_templates/30": [{}, 200, (e) => (e.modeles[0]!.nom = "Plantation d'automne")] },
    });
    renderPage("/hub/settings/list-templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation" });
    fireEvent.click(screen.getByRole("button", { name: "Modifier Plantation" }));
    const nom = await within(carte("Plantation")).findByLabelText("Nom du modèle");
    fireEvent.change(nom, { target: { value: "Plantation d'automne" } });
    fireEvent.click(within(carte("Plantation")).getByRole("button", { name: "Enregistrer" }));
    await attendreFocus("button", { name: "Modifier Plantation d'automne" });
    expect(appels.find((a) => a.method === "PATCH")?.body).toMatchObject({ todolist_template: { name: "Plantation d'automne" } });
    expect(annonce()).toHaveTextContent("Modèle « Plantation d'automne » enregistré.");
  });

  it("supprimer se confirme, puis le focus va au titre de la liste", async () => {
    stub("list-templates", "hub_reglages_modeles_listes", structuredClone(LISTES), {
      reponses: { "DELETE /api/v1/hub_settings/todolist_templates/30": [{}, 204, (e) => (e.modeles = [])] },
    });
    renderPage("/hub/settings/list-templates");
    await screen.findByRole("heading", { level: 3, name: "Plantation" });
    fireEvent.click(screen.getByRole("button", { name: "Supprimer Plantation" }));
    fireEvent.click(screen.getByRole("button", { name: "Supprimer le modèle" }));
    await attendreFocus("heading", { level: 2, name: "Modèles du hub (0)" });
  });
});
