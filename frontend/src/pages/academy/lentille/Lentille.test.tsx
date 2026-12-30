import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { DocumentsAcademy, TachesAcademy } from "../../../api/academyLentille";
import type { TacheProjet } from "../../../api/projectTodoset";
import { repondreSommaireVide } from "../../../test/sommaireVide";

// Trois écrans de la lentille Academy : la page Lieux (hors menu Réglages), Tâches, Documents.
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
  onglet("tasks", "Tâches", "/app/academy/tasks"),
  onglet("contacts", "Annuaire", "/academio/participants"),
  onglet("ideas", "Idées", "/academio/ideas"),
  onglet("reporting", "Reporting", "/academio/finances"),
  onglet("documents", "Documents", "/app/academy/documents"),
  onglet("settings", "Réglages", "/app/academy/settings/promo-codes"),
];

const tache = (id: number, title: string, extra: Partial<TacheProjet> = {}): TacheProjet => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null, assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const TACHES: TachesAcademy = {
  onglets: ONGLETS,
  filtre: { miennes: false, session_id: null },
  sessions: [
    { id: 5, nom: "Équipe Academy", du: null, au: null, groupe: "a_venir" },
    { id: 7, nom: "Taille des fruitiers", du: "2027-01-15", au: "2027-01-16", groupe: "a_venir" },
    { id: 9, nom: "Greffe d'automne", du: "2025-11-01", au: "2025-11-02", groupe: "passees" },
  ],
  destinations: [{ id: 5, nom: "Équipe Academy" }, { id: 7, nom: "Taille des fruitiers" }],
  personnes: [{ id: 1, nom: "Léa Martin" }, { id: 2, nom: "Noé Exemple" }],
  projets: [
    {
      id: 5, nom: "Équipe Academy", couleur: null, du: null, au: null,
      ouvrir: null,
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
      ouvrir: { libelle: "Ouvrir la session", url: "/app/academy/sessions/3/tasks" },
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
  taches = TACHES,
  documents,
  ecriture = 200,
}: { grants?: string[]; statut?: number; taches?: TachesAcademy; documents?: DocumentsAcademy; ecriture?: number } = {}) {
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
      if (url.endsWith("/my/academy/tasks/lists") && method === "POST") {
        if (ecriture === 422) return ok({ error: { code: "read_only_project" } }, 403);
        return ok({ liste: { id: 98, title: body.title, project_id: body.project_id, todoset_id: 97 } }, 201);
      }
      if (url.includes("/my/academy/tasks") && method === "POST") return ok({ tache: { id: 99, title: body.title, project_id: body.project_id } }, 201);
      if (url.includes("/my/academy/tasks")) return ok({ academy_tasks: taches });
      if (/\/recordings\/\d+$/.test(url) && method === "PATCH") return ok({});
      if (url.endsWith("/my/academy/documents/trainers_folder") && method === "POST") {
        if (ecriture === 422) return ok({ error: { code: "read_only_project" } }, 403);
        return ok({ dossier_formateurs_id: 101 }, 201);
      }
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

describe("Academy › Tâches", () => {
  it("projet par projet : titre, dates, liens de session, tâches ; lecture seule sans case ; pas de « Ouvrir le projet »", async () => {
    stub();
    renderPage("/academy/tasks");
    const equipe = await screen.findByRole("region", { name: "Équipe Academy" });
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(within(equipe).getByRole("checkbox", { name: "Réserver la salle" })).toBeInTheDocument();
    expect(within(equipe).getByRole("region", { name: "Communication" })).toBeInTheDocument();
    // Sous le titre de projet (h2), la liste descend d'un niveau.
    expect(within(equipe).getByRole("heading", { level: 3, name: "Communication" })).toBeInTheDocument();
    expect(within(equipe).queryByRole("link", { name: /Ouvrir le projet/ })).toBeNull();
    expect(screen.queryByRole("link", { name: /Ouvrir le projet/ })).toBeNull();

    const taille = screen.getByRole("region", { name: /Taille des fruitiers/ });
    expect(within(taille).getByRole("heading", { level: 2 })).toHaveTextContent("Taille des fruitiers15 au 16 janv. 2027");
    expect(within(taille).queryByRole("checkbox")).toBeNull();
    expect(within(taille).getByRole("img", { name: "Tâche à faire" })).toBeInTheDocument();
    expect(within(taille).queryByRole("link", { name: /Nouvelle liste/ })).toBeNull();
    expect(within(taille).getByRole("link", { name: "Ouvrir la session Taille des fruitiers" })).toHaveAttribute("href", "/academy/sessions/3/tasks");
    expect(screen.getByRole("link", { name: "Toutes" })).toHaveAttribute("aria-current", "page");
  });

  it("le filtre de session groupe À venir puis Passées", async () => {
    stub();
    renderPage("/academy/tasks");
    fireEvent.click(await screen.findByRole("combobox", { name: "Filtrer par session" }));
    const aVenir = screen.getByRole("group", { name: "À venir" });
    const passees = screen.getByRole("group", { name: "Passées" });
    expect(within(aVenir).getByRole("option", { name: "Équipe Academy" })).toBeInTheDocument();
    expect(within(aVenir).getByRole("option", { name: "Taille des fruitiers" })).toBeInTheDocument();
    expect(within(passees).getByRole("option", { name: "Greffe d'automne" })).toBeInTheDocument();
    const options = screen.getAllByRole("option").map((o) => o.textContent);
    expect(options.indexOf("Équipe Academy")).toBeLessThan(options.indexOf("Greffe d'automne"));
    expect(options.indexOf("Taille des fruitiers")).toBeLessThan(options.indexOf("Greffe d'automne"));
  });

  it("en écriture, l'écran Academy n'offre aucun geste que la v1 n'avait pas : ni cases de sélection, ni notification, ni hill chart, ni lien", async () => {
    stub();
    renderPage("/academy/tasks");
    const equipe = await screen.findByRole("region", { name: "Équipe Academy" });
    expect(within(equipe).getByRole("checkbox", { name: "Réserver la salle" })).toBeInTheDocument();
    expect(within(equipe).queryByRole("checkbox", { name: /Sélectionner/ })).toBeNull();
    expect(screen.queryByTestId("barre-groupee")).toBeNull();
    expect(screen.queryByRole("button", { name: /Me notifier/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Ne plus me notifier/ })).toBeNull();
    expect(screen.queryByText("Paramètres du hill chart")).toBeNull();
    expect(screen.queryByText("Copier le lien")).toBeNull();
  });

  it("les gestes de la v1 (renommer, ordre, groupes, menus ···) sont ceux de l'onglet Tâches d'un projet : pages React, plus de page v1", async () => {
    const [equipeBloc, ...autres] = TACHES.projets;
    const deuxListes = { ...equipeBloc!, todoset: { ...equipeBloc!.todoset!, listes: [...equipeBloc!.todoset!.listes, { ...equipeBloc!.todoset!.listes[0]!, id: 53, title: "Logistique", taches: [] }] } };
    stub({ taches: { ...TACHES, projets: [deuxListes, ...autres] } });
    renderPage("/academy/tasks");
    const equipe = await screen.findByRole("region", { name: "Équipe Academy" });
    // Le titre d'une liste ouvre sa page (renommer, décrire, déplacer, copier, archiver, corbeille), une tâche la sienne.
    expect(within(equipe).getByRole("link", { name: "Communication" })).toHaveAttribute("href", "/projects/5/todolists/52?from=academy");
    expect(within(equipe).getByRole("link", { name: "Publier le programme" })).toHaveAttribute("href", "/projects/5/todos/62?from=academy");
    // Déplacer / ordre / groupe : menu ··· de la liste (plus de liens à plat).
    fireEvent.click(within(equipe).getByRole("button", { name: "Actions de la liste Communication" }));
    const menu = within(equipe).getByRole("menu", { name: "Actions de la liste Communication" });
    expect(within(menu).getByRole("menuitem", { name: /Déplacer ou copier la liste Communication/ })).toHaveAttribute(
      "href",
      "/projects/5/todolists/52?from=academy#gestes-de-l-element",
    );
    expect(within(menu).getByRole("menuitem", { name: "Monter la liste Communication" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: /Ajouter un groupe à la liste Communication/ })).toBeInTheDocument();
    // La v1 n'offrait pas « Déplacer les listes » (tout l'outil) dans cet écran.
    expect(within(equipe).queryByRole("button", { name: /Déplacer les listes/ })).toBeNull();
    // Aucun lien ne repart vers la v1.
    expect(document.querySelector('a[href^="/ouvrir/"]')).toBeNull();
    // Un projet en lecture seule n'offre aucun geste d'organisation.
    const taille = screen.getByRole("region", { name: /Taille des fruitiers/ });
    expect(within(taille).queryByRole("button", { name: /Actions de la liste|Monter|Ajouter un groupe/ })).toBeNull();
  });

  it("cocher passe par la porte existante, avec le hub du projet, et l'annonce", async () => {
    const appels = stub();
    renderPage("/academy/tasks");
    fireEvent.click(await screen.findByRole("checkbox", { name: "Réserver la salle" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/recordings/61", hub: "1", body: { completed: true } }));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "« Réserver la salle » est accomplie.")).toBe(true));
  });

  it("le filtre de session ne part qu'au bouton « Filtrer »", async () => {
    const appels = stub();
    renderPage("/academy/tasks");
    const menu = await screen.findByRole("combobox", { name: "Filtrer par session" });
    const avant = appels.filter((a) => a.url.includes("/my/academy/tasks")).length;
    fireEvent.click(menu);
    fireEvent.click(screen.getByRole("option", { name: "Taille des fruitiers" }));
    expect(appels.filter((a) => a.url.includes("/my/academy/tasks")).length).toBe(avant);
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/my/academy/tasks?session_id=7"))).toBe(true));
  });

  it("« Les miennes » lit le filtre de l'URL", async () => {
    const appels = stub({ taches: { ...TACHES, filtre: { miennes: true, session_id: 7 } } });
    renderPage("/academy/tasks?filter=miennes&session_id=7");
    expect(await screen.findByRole("link", { name: "Les miennes" })).toHaveAttribute("aria-current", "page");
    expect(appels.some((a) => a.url.endsWith("/my/academy/tasks?session_id=7&filter=miennes"))).toBe(true);
    expect(screen.getByRole("combobox", { name: "Filtrer par session" })).toHaveValue("Taille des fruitiers");
  });

  it("« Ajouter une tâche » : où, échéance, pour qui ; l'ajout l'annonce et rend le focus", async () => {
    const appels = stub();
    renderPage("/academy/tasks");
    fireEvent.click(await screen.findByRole("button", { name: "Nouvelle tâche" }));
    const champ = screen.getByRole("textbox", { name: "Tâche" });
    await waitFor(() => expect(document.activeElement).toBe(champ));
    fireEvent.change(champ, { target: { value: "Commander les greffons" } });
    // « Dans » et « Pour » sont des listes avec recherche (données du hub) : on tape, puis on choisit.
    fireEvent.change(screen.getByRole("combobox", { name: "Dans" }), { target: { value: "taille" } });
    fireEvent.click(screen.getByRole("option", { name: "Taille des fruitiers" }));
    fireEvent.change(screen.getByLabelText("Échéance"), { target: { value: "2027-01-12" } });
    fireEvent.change(screen.getByRole("combobox", { name: "Pour" }), { target: { value: "noe" } });
    fireEvent.click(screen.getByRole("option", { name: "Noé Exemple" }));
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")?.body).toEqual({ project_id: 7, title: "Commander les greffons", due_on: "2027-01-12", assignee_ids: [2] }));
    await waitFor(() => expect(screen.getAllByRole("status")[0]).toHaveTextContent("« Commander les greffons » ajoutée dans Taille des fruitiers."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Nouvelle tâche" })));
  });

  it("« Nouvelle liste » d'une session sans outil Tâches : nom obligatoire, l'outil naît avec la liste, le focus rejoint le titre", async () => {
    const sansOutil: TachesAcademy = {
      ...TACHES,
      projets: [
        { ...TACHES.projets[0]!, id: 9, nom: "Session sans outil", todoset: null, projet: { ...TACHES.projets[0]!.projet, id: 9, name: "Session sans outil" } },
        { ...TACHES.projets[1]!, id: 11, nom: "Session lue seulement", todoset: null, projet: { ...TACHES.projets[1]!.projet, id: 11, name: "Session lue seulement", read_only: true } },
      ],
    };
    const appels = stub({ taches: sansOutil });
    renderPage("/academy/tasks");
    const bloc = await screen.findByRole("region", { name: "Session sans outil" });
    expect(within(bloc).getByText("Aucune liste pour l'instant.")).toBeInTheDocument();
    // En lecture seule, aucun geste.
    expect(within(screen.getByRole("region", { name: /Session lue seulement/ })).queryByRole("button", { name: "Nouvelle liste" })).toBeNull();

    fireEvent.click(within(bloc).getByRole("button", { name: "Nouvelle liste" }));
    const formulaire = within(bloc).getByRole("form", { name: "Nouvelle liste dans Session sans outil" });
    const champ = within(formulaire).getByRole("textbox", { name: "Nom de la liste" });
    await waitFor(() => expect(document.activeElement).toBe(champ));

    // Sans nom : le refus est rattaché au champ, le focus y revient, rien ne part.
    fireEvent.click(within(formulaire).getByRole("button", { name: "Créer la liste" }));
    expect(await within(formulaire).findByRole("alert")).toHaveTextContent("Donne un nom à la liste.");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveAccessibleDescription("Donne un nom à la liste.");
    expect(document.activeElement).toBe(champ);
    expect(appels.some((a) => a.method === "POST")).toBe(false);

    fireEvent.change(champ, { target: { value: "  Avant la session  " } });
    fireEvent.click(within(formulaire).getByRole("checkbox", { name: "Suivre cette liste sur la colline" }));
    fireEvent.click(within(formulaire).getByRole("button", { name: "Créer la liste" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/my/academy/tasks/lists", body: { project_id: 9, title: "Avant la session", track_on_hill: true } }));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Liste « Avant la session » créée dans Session sans outil.")).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(within(bloc).getByRole("heading", { level: 2 })));
  });

  it("« Nouvelle liste » : un refus du serveur se dit sur le champ, la saisie est gardée", async () => {
    const sansOutil: TachesAcademy = { ...TACHES, projets: [{ ...TACHES.projets[0]!, todoset: null }] };
    stub({ taches: sansOutil, ecriture: 422 });
    renderPage("/academy/tasks");
    fireEvent.click(await screen.findByRole("button", { name: "Nouvelle liste" }));
    const champ = screen.getByRole("textbox", { name: "Nom de la liste" });
    fireEvent.change(champ, { target: { value: "Liste refusée" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer la liste" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    expect(champ).toHaveValue("Liste refusée");
    expect(champ).toHaveAttribute("aria-invalid", "true");
  });

  it("rien à faire : le dit", async () => {
    stub({ taches: { ...TACHES, projets: [] } });
    renderPage("/academy/tasks");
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
  peut_ecrire: false,
  avis_formateurs: "Ce dossier est partagé avec les formateur·rices.",
  absence: null,
};

describe("Academy › Documents", () => {
  it("le coffre du projet du pôle, ses dossiers restent dans la lentille", async () => {
    stub({ documents: DOCUMENTS });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs Academy" })).toBeInTheDocument();
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Espace formateur" })).toHaveAttribute("href", "/academy/documents/101");
    expect(within(screen.getByRole("navigation", { name: "Sections de l'Academy" })).getByRole("link", { name: "Documents" })).toHaveAttribute("aria-current", "page");
    expect(screen.getByRole("link", { name: "Ouvrir dans le projet" })).toHaveAttribute("href", "/projects/5/documents");
    expect(screen.queryByText(DOCUMENTS.avis_formateurs)).toBeNull();
  });

  it("dans le dossier des formateur·rices : l'avis", async () => {
    stub({ documents: DOCUMENTS });
    renderPage("/academy/documents/101");
    expect(await screen.findByRole("heading", { level: 2, name: "Espace formateur" })).toBeInTheDocument();
    expect(screen.getByText(DOCUMENTS.avis_formateurs)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ouvrir dans le projet" })).toHaveAttribute("href", "/projects/5/documents/101");
  });

  it("quelqu'un qui écrit dans le projet fait naître le dossier des formateur·rices avant d'afficher le coffre", async () => {
    const appels = stub({ documents: { ...DOCUMENTS, dossier_formateurs_id: null, peut_ecrire: true } });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs Academy" })).toBeInTheDocument();
    expect(appels.filter((a) => a.method === "POST" && a.url.endsWith("/my/academy/documents/trainers_folder"))).toHaveLength(1);
  });

  it("le dossier existe déjà, ou la personne ne fait que lire : rien n'est créé", async () => {
    const appels = stub({ documents: { ...DOCUMENTS, peut_ecrire: true } });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs Academy" })).toBeInTheDocument();
    cleanup();
    const lecture = stub({ documents: { ...DOCUMENTS, dossier_formateurs_id: null, peut_ecrire: false } });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs Academy" })).toBeInTheDocument();
    expect([...appels, ...lecture].filter((a) => a.method === "POST")).toHaveLength(0);
  });

  it("un refus du serveur ne retient pas le coffre", async () => {
    stub({ documents: { ...DOCUMENTS, dossier_formateurs_id: null, peut_ecrire: true }, ecriture: 422 });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs Academy" })).toBeInTheDocument();
  });

  it("les gestes qui quittent la liste y reviennent (return_to=academy)", async () => {
    stub({ documents: DOCUMENTS });
    renderPage("/academy/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs Academy" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Document" })).toHaveAttribute("href", "/projects/5/documents/new?folder=100&return_to=academy");
    expect(screen.getByRole("link", { name: "Fichiers" })).toHaveAttribute("href", "/projects/5/documents/files/new?folder=100&return_to=academy");
    expect(screen.getByRole("link", { name: "Lien cloud" })).toHaveAttribute("href", "/projects/5/documents/links/new?folder=100&return_to=academy");
    expect(screen.getByRole("link", { name: "Dossier" })).toHaveAttribute("href", "/projects/5/documents/folders/new?folder=100&return_to=academy");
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
