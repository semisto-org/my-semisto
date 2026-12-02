import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { DocumentsAcademy, LieuxAcademy, TachesAcademy } from "../../../api/academyLentille";
import type { TacheProjet } from "../../../api/projectTodoset";
import { repondreSommaireVide } from "../../../test/sommaireVide";

// Trois onglets de la lentille Academy : Réglages › Lieux, Tâches, Documents.
// Chaque vue s'ouvre par son URL (initialEntries).

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url });
const ONGLETS = [
  onglet("activities", "Activités", "/app/academy"),
  onglet("tasks", "Tâches", "/app/academy/taches"),
  onglet("contacts", "Annuaire", "/academio/participants"),
  onglet("ideas", "Idées", "/academio/ideas"),
  onglet("reporting", "Reporting", "/academio/finances"),
  onglet("documents", "Documents", "/app/academy/documents"),
  onglet("settings", "Réglages", "/app/academy/reglages/lieux"),
];

const LIEUX: LieuxAcademy = {
  onglets: ONGLETS,
  sous_onglets: [onglet("locations", "Lieux", "/app/academy/reglages/lieux"), onglet("promo_codes", "Codes promo", "/academio/promo_codes")],
  lieux: [
    { id: 1, nom: "Atelier", adresse: null, description: null, type: null, capacite: null, hebergement: false, url: "/academio/locations/1/edit" },
    { id: 2, nom: "Verger du Nord", adresse: "Rue des Pommiers 1, 5000 Namur", description: "Accès PMR", type: "Ferme", capacite: 24, hebergement: true, url: "/academio/locations/2/edit" },
  ],
};

const tache = (id: number, title: string, extra: Partial<TacheProjet> = {}): TacheProjet => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null, assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const TACHES: TachesAcademy = {
  onglets: ONGLETS,
  filtre: { miennes: false, session_id: null },
  sessions: [{ id: 5, nom: "Équipe Academy" }, { id: 7, nom: "Taille des fruitiers" }],
  destinations: [{ id: 5, nom: "Équipe Academy" }, { id: 7, nom: "Taille des fruitiers" }],
  personnes: [{ id: 1, nom: "Léa Martin" }, { id: 2, nom: "Noé Exemple" }],
  projets: [
    {
      id: 5, nom: "Équipe Academy", couleur: null, du: null, au: null,
      ouvrir: { libelle: "Ouvrir le projet", url: "/app/projets/5/taches" }, nouvelle_liste: "/academio/tasks#academio-tasks-project-5",
      date: "2027-01-10",
      projet: { id: 5, name: "Équipe Academy", hub_id: 1, archived: false, read_only: false, outils: {} },
      todoset: {
        id: 50, title: "Tâches", listes_terminees_affichees: false,
        libres: { list_id: 51, taches: [tache(61, "Réserver la salle")], terminees: [] },
        listes: [{ id: 52, title: "Communication", description: null, terminee: false, taches: [tache(62, "Publier le programme", { assignees: [{ id: 1, name: "Léa Martin" }] })], groupes: [], terminees: [] }],
      },
    },
    {
      id: 7, nom: "Taille des fruitiers", couleur: "#EF4444", du: "2027-01-15", au: "2027-01-16",
      ouvrir: { libelle: "Ouvrir la session", url: "/participant_lists/3/tasks" }, nouvelle_liste: null,
      date: "2027-01-10",
      projet: { id: 7, name: "Taille des fruitiers", hub_id: 1, archived: false, read_only: true, outils: {} },
      todoset: {
        id: 70, title: "Tâches", listes_terminees_affichees: false,
        libres: { list_id: 71, taches: [tache(81, "Imprimer les feuilles")], terminees: [] },
        listes: [],
      },
    },
  ],
};

type Appel = { url: string; method: string; hub: string | null; body: unknown };

function stub({
  grants = ["academio"],
  statut = 200,
  lieux = LIEUX,
  taches = TACHES,
  documents,
}: { grants?: string[]; statut?: number; lieux?: LieuxAcademy; taches?: TachesAcademy; documents?: DocumentsAcademy } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (statut !== 200 && url.includes("/my/academy")) return ok({ error: { code: "insufficient_scope" } }, statut);
      if (url.includes("/my/academy/settings/locations")) return ok({ academy_locations: lieux });
      if (url.endsWith("/academio/locations") && method === "POST") return ok({ location: { id: 3, name: body.name } }, 201);
      if (url.includes("/my/academy/tasks") && method === "POST") return ok({ tache: { id: 99, title: body.title, project_id: body.project_id } }, 201);
      if (url.includes("/my/academy/tasks")) return ok({ academy_tasks: taches });
      if (/\/recordings\/\d+$/.test(url) && method === "PATCH") return ok({});
      if (url.includes("/my/academy/documents")) return ok({ academy_documents: documents });
      if (url.includes("/my/projects")) return ok({ my_projects: MES_PROJETS });
      if (url.endsWith("/projects/5")) return ok({ project: FICHE });
      if (url.endsWith("/drafts")) return ok({ drafts: [] });
      const v = /\/vaults\/(\d+)$/.exec(url);
      if (v && COFFRES[Number(v[1])]) return ok({ vault: COFFRES[Number(v[1])], truncated: false });
      const r = /\/recordings\/(\d+)$/.exec(url);
      if (r && COFFRES[Number(r[1])]) return ok({ recording: COFFRES[Number(r[1])] });
      return ok({ error: { code: "not_found" } }, 404);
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy › Réglages › Lieux", () => {
  it("la liste : fil d'Ariane, sous-onglet courant, fiche de chaque lieu, lien vers la fiche v1", async () => {
    stub();
    renderPage("/academy/reglages/lieux");
    const verger = await screen.findByRole("link", { name: "Verger du Nord" });
    expect(verger).toHaveAttribute("href", "/academio/locations/2/edit");
    const fil = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(fil).toHaveTextContent("Academy›Réglages›Lieux");
    expect(within(fil).getByText("Lieux")).toHaveAttribute("aria-current", "page");
    expect(within(screen.getByRole("navigation", { name: "Sections de l'Academy" })).getByRole("link", { name: "Réglages" })).toHaveAttribute("aria-current", "page");
    expect(within(screen.getByRole("navigation", { name: "Réglages" })).getByRole("link", { name: "Lieux" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("heading", { level: 2, name: "2 lieux" })).toBeInTheDocument();
    expect(screen.getByText("Rue des Pommiers 1, 5000 Namur · Accès PMR")).toBeInTheDocument();
    const fiche = screen.getByRole("list", { name: "Fiche de Verger du Nord" });
    expect(within(fiche).getAllByRole("listitem").map((li) => li.textContent)).toEqual(["Ferme", "24 places", "hébergement"]);
    expect(screen.queryByRole("list", { name: "Fiche de Atelier" })).toBeNull();
  });

  it("?new=1 ouvre l'ajout ; un nom manquant le dit, l'ajout l'annonce et rend le focus au bouton", async () => {
    const appels = stub();
    renderPage("/academy/reglages/lieux?new=1");
    const nom = await screen.findByRole("textbox", { name: "Nom" });
    await waitFor(() => expect(document.activeElement).toBe(nom));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter le lieu" }));
    expect(screen.getByRole("alert")).toHaveTextContent("Donne un nom au lieu.");
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(nom, { target: { value: "  Ferme des Exemples " } });
    fireEvent.change(screen.getByRole("textbox", { name: "Adresse" }), { target: { value: "Chemin 2" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter le lieu" }));
    await waitFor(() => expect(screen.getAllByRole("status")[0]).toHaveTextContent("Lieu « Ferme des Exemples » ajouté."));
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/academio/locations");
    expect(post.body).toEqual({ name: "Ferme des Exemples", address: "Chemin 2", description: "" });
    expect(screen.queryByRole("textbox", { name: "Nom" })).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Ajouter un lieu" })));
  });

  it("sans lieu : l'état vide offre l'ajout", async () => {
    stub({ lieux: { ...LIEUX, lieux: [] } });
    renderPage("/academy/reglages/lieux");
    expect(await screen.findByRole("heading", { name: "Aucun lieu de formation" })).toBeInTheDocument();
    fireEvent.click(screen.getAllByRole("button", { name: "Ajouter un lieu" })[1]!);
    expect(await screen.findByRole("textbox", { name: "Nom" })).toBeInTheDocument();
  });

  it("sans la lentille : accès réservé, et aucune requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/academy/reglages/lieux");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/academy"))).toBe(false);
  });

  it("un 403 du serveur : accès réservé", async () => {
    stub({ statut: 403 });
    renderPage("/academy/reglages/lieux");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });
});

describe("Academy › Tâches", () => {
  it("projet par projet : titre, dates, liens, tâches ; lecture seule sans case", async () => {
    stub();
    renderPage("/academy/taches");
    const equipe = await screen.findByRole("region", { name: "Équipe Academy" });
    expect(within(equipe).getByRole("checkbox", { name: "Réserver la salle" })).toBeInTheDocument();
    expect(within(equipe).getByRole("region", { name: "Communication" })).toBeInTheDocument();
    // Sous le titre de projet (h2), la liste descend d'un niveau.
    expect(within(equipe).getByRole("heading", { level: 3, name: "Communication" })).toBeInTheDocument();
    expect(within(equipe).getByRole("link", { name: "Ouvrir le projet Équipe Academy" })).toHaveAttribute("href", "/projets/5/taches");
    expect(within(equipe).getByRole("link", { name: "Nouvelle liste dans Équipe Academy" })).toHaveAttribute("href", "/academio/tasks#academio-tasks-project-5");

    const taille = screen.getByRole("region", { name: /Taille des fruitiers/ });
    expect(within(taille).getByRole("heading", { level: 2 })).toHaveTextContent("Taille des fruitiers15 au 16 janv. 2027");
    expect(within(taille).queryByRole("checkbox")).toBeNull();
    expect(within(taille).getByRole("img", { name: "Tâche à faire" })).toBeInTheDocument();
    expect(within(taille).queryByRole("link", { name: /Nouvelle liste/ })).toBeNull();
    expect(within(taille).getByRole("link", { name: "Ouvrir la session Taille des fruitiers" })).toHaveAttribute("href", "/participant_lists/3/tasks");
    expect(screen.getByRole("link", { name: "Toutes" })).toHaveAttribute("aria-current", "page");
  });

  it("cocher passe par la porte existante, avec le hub du projet, et l'annonce", async () => {
    const appels = stub();
    renderPage("/academy/taches");
    fireEvent.click(await screen.findByRole("checkbox", { name: "Réserver la salle" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/recordings/61", hub: "1", body: { completed: true } }));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "« Réserver la salle » est accomplie.")).toBe(true));
  });

  it("le filtre de session ne part qu'au bouton « Filtrer »", async () => {
    const appels = stub();
    renderPage("/academy/taches");
    const menu = await screen.findByRole("combobox", { name: "Filtrer par session" });
    const avant = appels.filter((a) => a.url.includes("/my/academy/tasks")).length;
    fireEvent.change(menu, { target: { value: "7" } });
    expect(appels.filter((a) => a.url.includes("/my/academy/tasks")).length).toBe(avant);
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/my/academy/tasks?session_id=7"))).toBe(true));
  });

  it("« Les miennes » lit le filtre de l'URL", async () => {
    const appels = stub({ taches: { ...TACHES, filtre: { miennes: true, session_id: 7 } } });
    renderPage("/academy/taches?filtre=miennes&session_id=7");
    expect(await screen.findByRole("link", { name: "Les miennes" })).toHaveAttribute("aria-current", "page");
    expect(appels.some((a) => a.url.endsWith("/my/academy/tasks?session_id=7&filtre=miennes"))).toBe(true);
    expect(screen.getByRole("combobox", { name: "Filtrer par session" })).toHaveValue("7");
  });

  it("« Ajouter une tâche » : où, échéance, pour qui ; l'ajout l'annonce et rend le focus", async () => {
    const appels = stub();
    renderPage("/academy/taches");
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une tâche" }));
    const champ = screen.getByRole("textbox", { name: "Tâche" });
    await waitFor(() => expect(document.activeElement).toBe(champ));
    fireEvent.change(champ, { target: { value: "Commander les greffons" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Dans" }), { target: { value: "7" } });
    fireEvent.change(screen.getByLabelText("Échéance"), { target: { value: "2027-01-12" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Pour" }), { target: { value: "2" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")?.body).toEqual({ project_id: 7, title: "Commander les greffons", due_on: "2027-01-12", assignee_ids: [2] }));
    await waitFor(() => expect(screen.getAllByRole("status")[0]).toHaveTextContent("« Commander les greffons » ajoutée dans Taille des fruitiers."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Ajouter une tâche" })));
  });

  it("rien à faire : le dit", async () => {
    stub({ taches: { ...TACHES, projets: [] } });
    renderPage("/academy/taches");
    expect(await screen.findByRole("heading", { name: "Aucune tâche à faire." })).toBeInTheDocument();
  });
});

const jours = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString();
const coffre = (id: number, title: string, parent: number | null) => ({
  id, title, bucket_id: 5, parent_id: parent, position: null, created_at: jours(3), updated_at: jours(3), recordable_type: "Vault" as const,
});
const COFFRES: Record<number, ReturnType<typeof coffre> & { folders: ReturnType<typeof coffre>[]; items: never[] }> = {
  100: { ...coffre(100, "Docs Academy", null), folders: [coffre(101, "Espace formateur", 100)], items: [] },
  101: { ...coffre(101, "Espace formateur", 100), folders: [], items: [] },
};
const MES_PROJETS = {
  vue: "tous",
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  projets: [
    { id: 5, name: "Équipe Academy", hub_id: 1, kind: "Standard", pole: null, resume: null, archived: false, hq: false, member: true, starred: false, read_only: false, membres: [], membres_total: 0, derniere_activite: jours(1), nouveau: false },
  ],
};
const FICHE = { id: 5, name: "Équipe Academy", status: "active", writable: true, tools: [{ id: 3, kind: "vault", name: "Docs", enabled: true, root_recording_id: 100 }] };

const DOCUMENTS: DocumentsAcademy = {
  onglets: ONGLETS,
  projet: { id: 5, nom: "Équipe Academy" },
  racine_id: 100,
  dossier_formateurs_id: 101,
  avis_formateurs: "Ce dossier est partagé avec les formateur·rices.",
  absence: null,
};

describe("Academy › Documents", () => {
  it("le coffre du projet du pôle, ses dossiers restent dans la lentille", async () => {
    stub({ documents: DOCUMENTS });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs Academy" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Espace formateur" })).toHaveAttribute("href", "/academy/documents/101");
    expect(within(screen.getByRole("navigation", { name: "Sections de l'Academy" })).getByRole("link", { name: "Documents" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Ouvrir dans le projet" })).toHaveAttribute("href", "/projets/5/documents");
    expect(screen.queryByText(DOCUMENTS.avis_formateurs)).toBeNull();
  });

  it("dans le dossier des formateur·rices : l'avis", async () => {
    stub({ documents: DOCUMENTS });
    renderPage("/academy/documents/101");
    expect(await screen.findByRole("heading", { level: 2, name: "Espace formateur" })).toBeInTheDocument();
    expect(screen.getByText(DOCUMENTS.avis_formateurs)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ouvrir dans le projet" })).toHaveAttribute("href", "/projets/5/documents/101");
  });

  it("sans coffre : la phrase de la v1", async () => {
    stub({
      documents: {
        ...DOCUMENTS, projet: { id: 5, nom: "Équipe Academy" }, racine_id: null, dossier_formateurs_id: null,
        absence: { cle: "no_vault", titre: "Le projet Équipe Academy n'a pas d'outil Docs et fichiers", texte: "Ajoutez l'outil Docs et fichiers au projet." },
      },
    });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { name: "Le projet Équipe Academy n'a pas d'outil Docs et fichiers" })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Ouvrir dans le projet" })).toBeNull();
  });
});
