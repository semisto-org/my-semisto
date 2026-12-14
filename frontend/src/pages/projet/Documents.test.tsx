import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { remonter, type VueDuLecteur, type Brouillon, type ContenuDossier, type Dossier, type ElementCoffre, type FicheProjet, type Maillon } from "../../api/documents";
import type { MesProjets } from "../../api/myProjects";
import { genreDeFichier, taille, trier, type Tri } from "./Documents";
import { attendreFocus } from "../../test/attentes";

// Les octets d'un fichier déposé ne partent pas dans ces tests : l'envoi direct
// rend un `signed_id`, le reste du chemin (POST /my/projects/:id/uploads) est réel.
vi.mock("../../api/envoiDirect", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../../api/envoiDirect")>()),
  envoyerFichier: vi.fn(async () => "signe-1"),
}));

// Chaque vue s'ouvre par son URL (initialEntries) : jamais de navigation
// React Router au clic dans ces tests (Node 24 + jsdom + undici).

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const jours = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString();

const PROJETS: MesProjets = {
  vue: "tous",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  types: [], dossiers: [], accueil: { qg: [], mis_en_avant: [], actifs: [], modeles: [], recents: [] },
  projets: [
    {
      id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, folder_id: null, kind: "Standard", kind_key: "circle", featured: false, ouvert: false, pole: null, resume: null, archived: false, hq: false,
      member: true, starred: false, read_only: false, membres: [], membres_total: 0, derniere_activite: jours(1), nouveau: false,
    },
  ],
};

const FICHE: FicheProjet = {
  id: 7, name: "Forêt comestible d'Erpent", status: "active", writable: true,
  tools: [
    { id: 1, kind: "message_board", name: "Le fil", enabled: true, root_recording_id: 50 },
    { id: 2, kind: "todoset", name: "À faire", enabled: true, root_recording_id: 60 },
    { id: 3, kind: "vault", name: "Docs & fichiers", enabled: true, root_recording_id: 100 },
  ],
};

const base = (id: number, title: string, parent: number | null, age: number, position: number | null = null) => ({
  id, title, bucket_id: 7, parent_id: parent, position, created_at: jours(age), updated_at: jours(age),
});
const dossier = (id: number, title: string, parent: number | null, age: number, position: number | null = null): Dossier => ({
  ...base(id, title, parent, age, position), recordable_type: "Vault",
});
const contenu = (d: Dossier, folders: Dossier[] = [], items: ElementCoffre[] = []): ContenuDossier => ({ ...d, folders, items });

const RACINE = dossier(100, "Docs & fichiers", null, 30);
const PLANS = dossier(101, "Plans", 100, 20, 3);
const ADMIN = dossier(103, "Administratif", 100, 1, 6);
const ARCHIVES = dossier(102, "Archives", 101, 15);

// L'ordre du serveur (« par type ») : dossiers puis documents, fichiers, liens.
const ITEMS: ElementCoffre[] = [
  { ...base(201, "Compte rendu de visite", 100, 2, 2), recordable_type: "Document" },
  { ...base(202, "Bilan 2026.pdf", 100, 10, 1), recordable_type: "Upload", caption: "Version signée", file: { filename: "Bilan 2026.pdf", content_type: "application/pdf", byte_size: 2_516_582 } },
  { ...base(205, "Notes brutes", 100, 4, 5), recordable_type: "Upload", caption: null, file: { filename: "notes", content_type: "application/octet-stream", byte_size: 900 } },
  { ...base(203, "Tableau des semis", 100, 5, 4), recordable_type: "CloudLink", cloud_link: { url: "https://docs.example.org/tableau", service: null } },
  { ...base(204, "Lien douteux", 100, 6, null), recordable_type: "CloudLink", cloud_link: { url: "javascript:alert(1)", service: null } },
];

const DOSSIERS: Record<number, ContenuDossier> = {
  100: contenu(RACINE, [PLANS, ADMIN], ITEMS),
  101: contenu(PLANS, [ARCHIVES], [{ ...base(301, "Plan de plantation", 101, 3), recordable_type: "Document" }]),
  102: contenu(ARCHIVES),
  103: contenu(ADMIN),
  // Un dossier d'un autre projet, et un dossier de ce projet hors de tout coffre connu.
  600: contenu({ ...dossier(600, "Ailleurs", 650, 1), bucket_id: 8 }),
  700: contenu(dossier(700, "Égaré", 701, 1)),
  // Un second coffre du projet.
  900: contenu(dossier(900, "Archives du chantier", null, 40)),
};

const MAILLONS: Record<number, Maillon> = {
  100: RACINE, 101: PLANS, 102: ARCHIVES, 103: ADMIN, 650: { ...dossier(650, "Racine voisine", null, 1), bucket_id: 8 },
  701: dossier(701, "Sans racine", null, 1), 900: dossier(900, "Archives du chantier", null, 40),
};

const BROUILLONS: Brouillon[] = [
  { id: 41, kind: "document", title: "Compte rendu de juin", body: "<div>Premières <strong>lignes</strong></div>", publish_at: null, scheduled: false, destination_id: 100 },
  { id: 42, kind: "document", title: "", body: "<div>Ailleurs</div>", publish_at: null, scheduled: false, destination_id: 101 },
  { id: 43, kind: "message", title: "Un message", body: "<div>Non</div>", publish_at: null, scheduled: false, destination_id: 100 },
];

type Options = {
  fiche?: Partial<FicheProjet>;
  tronque?: boolean;
  panne?: { fois: number };
  refus?: string;
  vue?: VueDuLecteur;
  refusExpansion?: boolean;
  refusZip?: boolean;
  refusRangement?: boolean;
};

function stub(o: Options = {}) {
  const appels: { url: string; hub: string | null; method: string; body?: Record<string, unknown> }[] = [];
  const fiche = { ...structuredClone(FICHE), ...structuredClone(o.fiche ?? {}) };
  // L'ordre rangé à la main, tenu comme le ferait le serveur.
  const positions = new Map<number, number>();
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, hub: headers["X-Hub-Id"] ?? null, method: init.method ?? "GET", body: init.body ? JSON.parse(init.body as string) : undefined });
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      const absent = () => Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      if (url.endsWith("/me")) return ok(ME);
      if (/\/my\/projects\/7\/vaults\/\d+\/archive$/.test(url)) {
        if (o.refusZip) return Promise.resolve(new Response(JSON.stringify({ error: { code: "boom" } }), { status: 500 }));
        const corps = JSON.parse(init.body as string) as { ids: number[] };
        return Promise.resolve(new Response(JSON.stringify({ bulk_action: "download", count: corps.ids.length, archive: { state: "preparing" } }), { status: 202 }));
      }
      if (url.endsWith("/my/projects/7/uploads")) return ok({ uploads: [{ id: 900, title: "plan.pdf" }], failures: [] });
      if (/\/vaults\/\d+\/reorder$/.test(url)) {
        if (o.refusRangement) return Promise.resolve(new Response(JSON.stringify({ error: { code: "read_only_project" } }), { status: 403 }));
        (JSON.parse(init.body as string) as { ids: number[] }).ids.forEach((id, i) => positions.set(id, i));
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (url.includes("/my/projects")) return ok({ my_projects: structuredClone(PROJETS) });
      if (url.endsWith("/projects/7")) return ok({ project: fiche });
      if (url.endsWith("/drafts")) return ok({ drafts: structuredClone(BROUILLONS) });
      if (/\/vaults\/\d+\/bulk$/.test(url)) {
        if (o.refus) return Promise.resolve(new Response(JSON.stringify({ error: { code: o.refus } }), { status: 403 }));
        const corps = JSON.parse(init.body as string) as { bulk_action: string; ids: number[] };
        return ok({ bulk_action: corps.bulk_action, count: corps.ids.length });
      }
      if (/\/vaults\/\d+\/expansion$/.test(url) || url.endsWith("/vault_folders/keep_open")) {
        if (o.refusExpansion) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
        return Promise.resolve(new Response(url.endsWith("keep_open") ? JSON.stringify({ keep_folders_open: true }) : null, { status: url.endsWith("keep_open") ? 200 : 204 }));
      }
      const v = /\/vaults\/(\d+)$/.exec(url);
      if (v) {
        if (o.panne && o.panne.fois > 0) {
          o.panne.fois -= 1;
          return Promise.resolve(new Response("{}", { status: 500 }));
        }
        const d = DOSSIERS[Number(v[1])];
        const range = (x: ContenuDossier): ContenuDossier => ({
          ...x,
          folders: x.folders.map((f) => ({ ...f, position: positions.get(f.id) ?? f.position })),
          items: x.items.map((f) => ({ ...f, position: positions.get(f.id) ?? f.position })),
        });
        return d ? ok({ vault: structuredClone(range(d)), truncated: !!o.tronque, ...(o.vue ? { view: structuredClone(o.vue) } : {}) }) : absent();
      }
      const r = /\/recordings\/(\d+)$/.exec(url);
      if (r && MAILLONS[Number(r[1])]) return ok({ recording: structuredClone(MAILLONS[Number(r[1])]) });
      return absent();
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

const titres = () => [...document.querySelectorAll("li[data-type] p a")].map((a) => a.textContent);
const dossierAffiche = (nom: string) => screen.findByRole("heading", { level: 2, name: nom });

describe("Documents d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la racine : en-tête, onglets nommés comme les outils, éléments typés, tout avec le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const h1 = screen.getByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(within(h1.closest("header") as HTMLElement).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projets");
    const onglets = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(onglets).getByRole("link", { name: "Le fil" })).toHaveAttribute("href", "/projets/7/messages");
    expect(within(onglets).getByRole("link", { name: "À faire" })).toHaveAttribute("href", "/projets/7/taches");
    expect(within(onglets).getByText("Docs & fichiers")).toHaveAttribute("aria-current", "page");
    // « Activité » suit l'accueil, sa place en v1 ; ce n'est pas la page courante.
    const activite = within(onglets).getByRole("link", { name: "Activité" });
    expect(activite).toHaveAttribute("href", "/projets/7/activite");
    expect(activite).not.toHaveAttribute("aria-current");
    expect(within(onglets).getAllByRole("link").map((l) => l.textContent).slice(0, 2)).toEqual(["Accueil du projet", "Activité"]);

    // Un seul dossier lu, sans `recursive`, et tout part avec le hub du projet.
    const contenus = appels.filter((a) => /\/(projects\/7|vaults|recordings|drafts)/.test(a.url));
    expect(contenus.every((a) => a.hub === "2")).toBe(true);
    expect(appels.some((a) => a.url.endsWith("/vaults/100"))).toBe(true);
    expect(appels.some((a) => a.url.includes("recursive"))).toBe(false);

    expect(screen.getByRole("link", { name: "Plans" })).toHaveAttribute("href", "/projets/7/documents/101");
    expect(screen.getByRole("link", { name: "Compte rendu de visite" })).toHaveAttribute("href", "/projets/7/documents/document/201");
    expect(screen.getByRole("link", { name: "Bilan 2026.pdf" })).toHaveAttribute("href", "/projets/7/documents/fichier/202");
    expect(screen.getByRole("link", { name: "Tableau des semis" })).toHaveAttribute("href", "/projets/7/documents/lien/203");

    const dossiers = [...document.querySelectorAll('li[data-type="Vault"] p:nth-of-type(2)')].map((p) => p.firstChild?.textContent);
    expect(dossiers).toEqual(["Dossier", "Dossier"]);
    expect(screen.queryByText(/élément/)).not.toBeInTheDocument();
    expect(screen.getByText(/^Fichier PDF · 2,4 Mo/)).toBeInTheDocument();
    expect(screen.getByText("Version signée")).toBeInTheDocument();
    expect(screen.getByText(/^Fichier · 900 octets/)).toBeInTheDocument();
    expect(screen.getByText(/^Lien cloud · docs\.example\.org/)).toBeInTheDocument();

    const externe = screen.getByRole("link", { name: "Ouvrir le lien Tableau des semis (nouvel onglet)" });
    expect(externe).toHaveAttribute("href", "https://docs.example.org/tableau");
    expect(externe).toHaveAttribute("target", "_blank");
    expect(externe).toHaveAttribute("rel", "noopener noreferrer");
    expect(screen.queryByRole("link", { name: /Ouvrir le lien Lien douteux/ })).not.toBeInTheDocument();

    // Plus de renvoi à l'ancienne version au bas d'un dossier : les gestes groupés y sont.
    expect(screen.queryByRole("link", { name: "Ouvrir dans l'ancienne version" })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Sélectionner" })).toBeInTheDocument();
    expect(screen.queryByRole("navigation", { name: "Dossiers" })).not.toBeInTheDocument();
    expect(screen.queryByText("Lecture seule")).not.toBeInTheDocument();
  });

  it("le menu « + Nouveau » : les quatre écrans v2, dans ce dossier ; la racine ne se renomme pas", async () => {
    stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const bascule = screen.getByText("Nouveau", { selector: "summary" });
    expect(bascule).toHaveAccessibleName("Nouveau dans ce dossier");
    const menu = bascule.closest("details") as HTMLElement;
    expect(within(menu).getByRole("link", { name: "Document" })).toHaveAttribute("href", "/projets/7/documents/nouveau?dossier=100");
    expect(within(menu).getByRole("link", { name: "Lien cloud" })).toHaveAttribute("href", "/projets/7/documents/liens/nouveau?dossier=100");
    expect(within(menu).getByRole("link", { name: "Fichiers" })).toHaveAttribute("href", "/projets/7/documents/fichiers/nouveau?dossier=100");
    expect(within(menu).getByRole("link", { name: "Dossier" })).toHaveAttribute("href", "/projets/7/documents/dossiers/nouveau?dossier=100");
    expect(within(menu).getAllByRole("link")).toHaveLength(4);
    expect(screen.queryByRole("link", { name: /^Renommer ou déplacer/ })).not.toBeInTheDocument();
  });

  it("le menu se ferme à Échap et rend le focus à son bouton", async () => {
    stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const bascule = screen.getByText("Nouveau", { selector: "summary" });
    const menu = bascule.closest("details") as HTMLDetailsElement;
    menu.open = true;
    const document_ = within(menu).getByRole("link", { name: "Document" });
    document_.focus();
    fireEvent.keyDown(document_, { key: "Escape" });
    expect(menu.open).toBe(false);
    expect(document.activeElement).toBe(bascule);
  });

  it("le menu se ferme quand le focus le quitte, ou sur un clic dehors", async () => {
    stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const bascule = screen.getByText("Nouveau", { selector: "summary" });
    const menu = bascule.closest("details") as HTMLDetailsElement;
    menu.open = true;
    const lien = within(menu).getByRole("link", { name: "Lien cloud" });
    lien.focus();
    // Le focus passe à un autre lien du menu : il reste ouvert.
    within(menu).getByRole("link", { name: "Document" }).focus();
    expect(menu.open).toBe(true);
    // Puis au tri, que le panneau couvrait : il se ferme.
    screen.getByRole("button", { name: "Par nom" }).focus();
    expect(menu.open).toBe(false);

    menu.open = true;
    fireEvent.mouseDown(screen.getByRole("heading", { level: 1 }));
    expect(menu.open).toBe(false);
  });

  it("un sous-dossier : le fil d'Ariane remonte les parents jusqu'à la racine du coffre", async () => {
    const appels = stub();
    renderPage("/projets/7/documents/102");
    await dossierAffiche("Archives");
    const fil = screen.getByRole("navigation", { name: "Dossiers" });
    expect(within(fil).getByRole("link", { name: "Docs & fichiers" })).toHaveAttribute("href", "/projets/7/documents");
    expect(within(fil).getByRole("link", { name: "Plans" })).toHaveAttribute("href", "/projets/7/documents/101");
    expect(within(fil).getByText("Archives")).toHaveAttribute("aria-current", "page");
    expect(appels.some((a) => a.url.endsWith("/recordings/101"))).toBe(true);
    expect(appels.some((a) => a.url.endsWith("/recordings/100"))).toBe(true);
    expect(screen.getByText("Ce dossier est vide.")).toBeInTheDocument();
    const menu = screen.getByText("Nouveau", { selector: "summary" }).closest("details") as HTMLElement;
    expect(within(menu).getByRole("link", { name: "Document" })).toHaveAttribute("href", "/projets/7/documents/nouveau?dossier=102");
    expect(screen.getByRole("link", { name: "Renommer ou déplacer ce dossier" })).toHaveAttribute("href", "/projets/7/documents/dossier/102/modifier");
  });

  it.each<[string, string[]]>([
    ["", ["Plans", "Administratif", "Compte rendu de visite", "Bilan 2026.pdf", "Notes brutes", "Tableau des semis", "Lien douteux"]],
    ["?tri=nom", ["Administratif", "Plans", "Compte rendu de visite", "Bilan 2026.pdf", "Notes brutes", "Lien douteux", "Tableau des semis"]],
    ["?tri=recents", ["Administratif", "Plans", "Compte rendu de visite", "Notes brutes", "Bilan 2026.pdf", "Tableau des semis", "Lien douteux"]],
    ["?tri=manuel", ["Bilan 2026.pdf", "Compte rendu de visite", "Plans", "Tableau des semis", "Notes brutes", "Administratif", "Lien douteux"]],
  ])("tri %s, lu dans l'URL", async (requete, attendu) => {
    stub();
    renderPage(`/projets/7/documents${requete}`);
    await dossierAffiche("Docs & fichiers");
    expect(titres()).toEqual(attendu);
    const actif = { "": "Par type", "?tri=nom": "Par nom", "?tri=recents": "Récents", "?tri=manuel": "Rangés à la main" }[requete] as string;
    expect(screen.getByRole("button", { name: actif })).toHaveAttribute("aria-pressed", "true");
  });

  it("le filtre sur le nom, annoncé, et le compte complet quand on le vide", async () => {
    stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const champ = screen.getByRole("searchbox", { name: "Filtrer par nom" });
    fireEvent.change(champ, { target: { value: "plan" } });
    expect(titres()).toEqual(["Plans"]);
    expect(screen.getByRole("status")).toHaveTextContent("1 élément.");
    fireEvent.change(champ, { target: { value: "verger" } });
    expect(screen.getByText(/Aucun élément ne correspond à/, { selector: "p:not([role])" })).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Aucun élément ne correspond à « verger ».");
    fireEvent.change(champ, { target: { value: "" } });
    expect(screen.getByRole("status")).toHaveTextContent("7 éléments.");
  });

  it("l'annonce laissée par l'écran d'avant : dite une fois le dossier affiché, focus au titre, puis effacée", async () => {
    stub();
    const router = createMemoryRouter(routes, { initialEntries: [{ pathname: "/projets/7/documents/101", state: { annonce: "Document mis à la corbeille." } }] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await dossierAffiche("Plans");
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Document mis à la corbeille."));
    await attendreFocus("heading", { level: 1 });
    expect(router.state.location.state).toBeNull();
    expect(screen.getByRole("link", { name: "Plan de plantation" })).toHaveAttribute("href", "/projets/7/documents/document/301");
  });

  it("« Continuer la rédaction… » : mes brouillons de document pour ce dossier seulement", async () => {
    stub();
    renderPage("/projets/7/documents");
    const encart = await screen.findByRole("region", { name: "Continuer la rédaction…" });
    expect(within(encart).getByRole("link", { name: "Compte rendu de juin" })).toHaveAttribute("href", "/projets/7/documents/nouveau?dossier=100&brouillon=41");
    expect(within(encart).getByText("Premières lignes")).toBeInTheDocument();
    expect(within(encart).getAllByRole("listitem")).toHaveLength(1);
  });

  it("projet en lecture seule : aucun geste d'écriture", async () => {
    stub({ fiche: { writable: false } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.queryByText("Nouveau", { selector: "summary" })).not.toBeInTheDocument();
  });

  it("zip du dossier entier : la demande est cachée au lecteur (la v1 la refuse), présente pour qui écrit", async () => {
    stub({ vue: sansArchive, fiche: { writable: false } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.queryByRole("link", { name: "Télécharger ce dossier" })).not.toBeInTheDocument();
    cleanup();
    stub({ vue: sansArchive });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger ce dossier" })).toBeInTheDocument();
  });

  it("zip : le lecteur garde le lien de l'archive prête, sans aucune demande", async () => {
    stub({ vue: { ...sansArchive, archive: { state: "ready", file: { filename: "docs.zip", byte_size: 2048, download_url: "https://exemple.org/zip/signe" } } }, fiche: { writable: false } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger l'archive (2 Ko)" })).toHaveAttribute("href", "https://exemple.org/zip/signe");
    expect(screen.queryByRole("link", { name: "Préparer une nouvelle archive" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Télécharger ce dossier" })).not.toBeInTheDocument();
  });

  it("zip : le lecteur voit l'état « en préparation », sans lien de demande", async () => {
    stub({ vue: { ...sansArchive, archive: { state: "preparing", file: null } }, fiche: { writable: false } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByText("L'archive de ce dossier est en préparation…")).toHaveAttribute("role", "status");
    expect(screen.queryByRole("link", { name: "Télécharger ce dossier" })).not.toBeInTheDocument();
  });

  it("projet archivé : la pastille, et les gestes restent (la v1 écrit encore)", async () => {
    stub({ fiche: { status: "archived" } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByText("Lecture seule")).not.toBeInTheDocument();
    expect(screen.getByText("Nouveau", { selector: "summary" })).toBeInTheDocument();
  });

  it("dossier coupé par le serveur : on le dit, sans lien qui bouclerait vers cet écran", async () => {
    stub({ tronque: true });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByText(/La liste est coupée/)).toBeInTheDocument();
    // `/ouvrir/recording/:id` renvoie vers cet écran (`LienV2`) : plus de lien « ancienne version ».
    expect(screen.queryByRole("link", { name: "Tout voir dans l'ancienne version" })).toBeNull();
  });

  it("erreur de chargement : Réessayer recharge et rend le focus au titre", async () => {
    stub({ panne: { fois: 3 } });
    renderPage("/projets/7/documents");
    fireEvent.click(await screen.findByRole("button", { name: "Réessayer" }, { timeout: 6000 }));
    await dossierAffiche("Docs & fichiers");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1 })));
  }, 10_000);

  it("projet introuvable ou d'un hub qui n'est pas le mien", async () => {
    stub();
    renderPage("/projets/99/documents");
    expect(await screen.findByText("Ce projet est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  it.each([
    ["inexistant", 999],
    ["d'un autre projet", 600],
    ["dont la remontée n'atteint aucun coffre du projet", 700],
  ])("dossier %s : introuvable", async (_, id) => {
    stub();
    renderPage(`/projets/7/documents/${id}`);
    expect(await screen.findByText("Ce dossier est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir aux documents" })).toHaveAttribute("href", "/projets/7/documents");
  });

  it("un second coffre du projet : il s'ouvre, l'onglet prend son nom", async () => {
    stub({ fiche: { tools: [...FICHE.tools, { id: 9, kind: "vault", name: "Archives", enabled: true, root_recording_id: 900 }] } });
    renderPage("/projets/7/documents/900");
    await dossierAffiche("Archives du chantier");
    expect(within(screen.getByRole("navigation", { name: "Outils du projet" })).getByText("Archives")).toHaveAttribute("aria-current", "page");
  });

  it("outil Documents désactivé", async () => {
    stub({ fiche: { tools: FICHE.tools.map((t) => (t.kind === "vault" ? { ...t, enabled: false } : t)) } });
    renderPage("/projets/7/documents");
    expect(await screen.findByText("Cet outil est désactivé.")).toBeInTheDocument();
  });

  it("pas d'outil Documents, ni Messages : on le dit, et l'onglet absent n'est pas affiché", async () => {
    stub({ fiche: { tools: FICHE.tools.filter((t) => t.kind === "todoset") } });
    renderPage("/projets/7/documents");
    expect(await screen.findByText(/Ce projet n'a pas d'outil Documents\./)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Retour au projet" })).toHaveAttribute("href", "/projets/7");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    const onglets = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(onglets).queryByRole("link", { name: "Le fil" })).not.toBeInTheDocument();
    expect(within(onglets).getByRole("link", { name: "À faire" })).toBeInTheDocument();
  });
});

describe("gestes groupés d'un dossier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const ouvrir = async () => {
    const appels = stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Sélectionner" }));
    // Le focus arrive sur la barre : on l'attend avant d'agir, comme le ferait une personne.
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    return appels;
  };
  const bulk = (appels: { url: string; method: string; body?: Record<string, unknown> }[]) => appels.filter((a) => a.url.endsWith("/vaults/100/bulk"));

  it("sélectionner : la barre apparaît, le compte est dit, et Annuler rend le focus au bouton", async () => {
    await ouvrir();
    const barre = screen.getByRole("region", { name: "Actions sur la sélection" });
    expect(within(barre).getByRole("status")).toHaveTextContent("Aucun élément sélectionné");
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    expect(within(barre).getByRole("status")).toHaveTextContent("1 élément sélectionné");
    fireEvent.click(within(barre).getByRole("button", { name: "Tout sélectionner" }));
    expect(within(barre).getByRole("status")).toHaveTextContent("7 éléments sélectionnés");
    fireEvent.click(within(barre).getByRole("button", { name: "Annuler la sélection" }));
    expect(screen.queryByRole("region", { name: "Actions sur la sélection" })).not.toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
  });

  it("archiver puis renommer : le geste part avec les ids et le hub du projet, le retour est annoncé", async () => {
    const appels = await ouvrir();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Archiver" }));
    expect(await screen.findByText("1 élément archivé.")).toBeInTheDocument();
    expect(bulk(appels)[0]!).toMatchObject({ method: "POST", hub: "2", body: { bulk_action: "archive", ids: [202] } });

    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Notes brutes" }));
    const nom = screen.getByRole("textbox", { name: "Nouveau nom (1 élément)" });
    fireEvent.change(nom, { target: { value: "Notes de terrain" } });
    fireEvent.click(screen.getByRole("button", { name: "Renommer" }));
    expect(await screen.findByText("Élément renommé.")).toBeInTheDocument();
    expect(bulk(appels)[1]!.body).toMatchObject({ bulk_action: "rename", ids: [205], title: "Notes de terrain" });
  });

  it("sans sélection : l'erreur est annoncée et prend le focus, rien ne part", async () => {
    const appels = await ouvrir();
    fireEvent.click(screen.getByRole("button", { name: "Archiver" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Choisis au moins un élément.");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
    expect(bulk(appels)).toHaveLength(0);
  });

  it("renommer sans nom : l'erreur est rattachée au champ, qui a le focus", async () => {
    const appels = await ouvrir();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Notes brutes" }));
    const nom = screen.getByRole("textbox", { name: "Nouveau nom (1 élément)" });
    fireEvent.change(nom, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Renommer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris le nouveau nom.");
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveFocus();
    expect(nom.getAttribute("aria-describedby")).toBe(screen.getByRole("alert").id);
    expect(bulk(appels)).toHaveLength(0);
  });

  it("corbeille : confirmer d'abord, puis le geste part", async () => {
    const appels = await ouvrir();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    expect(bulk(appels)).toHaveLength(0);
    await attendreFocus("button", { name: "Mettre à la corbeille" });
    fireEvent.click(screen.getAllByRole("button", { name: "Mettre à la corbeille" })[0]!);
    expect(await screen.findByText("1 élément mis à la corbeille.")).toBeInTheDocument();
    expect(bulk(appels)[0]!.body).toMatchObject({ bulk_action: "trash", ids: [202] });
  });

  it("corbeille : Annuler referme la confirmation et rend le focus au bouton « Mettre à la corbeille »", async () => {
    const appels = await ouvrir();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    const groupe = await screen.findByRole("group", { name: "Mettre à la corbeille" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Annuler" }));
    expect(screen.queryByRole("group", { name: "Mettre à la corbeille" })).not.toBeInTheDocument();
    await attendreFocus("button", { name: "Mettre à la corbeille" });
    expect(screen.getByRole("button", { name: "Mettre à la corbeille" })).toHaveFocus();
    expect(bulk(appels)).toHaveLength(0);
  });

  it("déplacer vers un sous-dossier choisi dans la liste cherchable", async () => {
    const appels = await ouvrir();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    const champ = screen.getByRole("combobox", { name: "Dossier de destination" });
    fireEvent.focus(champ);
    fireEvent.change(champ, { target: { value: "Plans" } });
    fireEvent.click(await screen.findByRole("option", { name: "Plans" }));
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByText("1 élément déplacé.")).toBeInTheDocument();
    expect(bulk(appels)[0]!.body).toMatchObject({ bulk_action: "move", ids: [202], target_folder_id: 101 });
  });

  it("refus du serveur : dit en clair, sans rien annoncer comme fait", async () => {
    const appels = stub({ refus: "read_only_project" });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Sélectionner" }));
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Archiver" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    expect(screen.queryByText("1 élément archivé.")).not.toBeInTheDocument();
    expect(bulk(appels)).toHaveLength(1);
  });
});

const sansArchive: VueDuLecteur = { keep_folders_open: false, open_folder_ids: [], archive: { state: "none", file: null } };
const patchs = (appels: ReturnType<typeof stub>) => appels.filter((a) => a.method === "PATCH");

describe("filtres par type, archive et dossiers ouverts", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le type vient de l'URL : ?type=fichiers ne garde que les fichiers, et un bouton le change", async () => {
    stub({ vue: sansArchive });
    renderPage("/projets/7/documents?type=fichiers");
    await dossierAffiche("Docs & fichiers");
    expect(titres()).toEqual(["Bilan 2026.pdf", "Notes brutes"]);
    expect(screen.getByRole("button", { name: "Fichiers" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Dossiers" }));
    await waitFor(() => expect(titres()).toEqual(["Plans", "Administratif"]));
    fireEvent.click(screen.getByRole("button", { name: "Tout" }));
    await waitFor(() => expect(titres()).toHaveLength(7));
  });

  it("le type de fichier : les extensions présentes seulement, ?fichier= filtre, une extension inconnue ne filtre rien", async () => {
    stub({ vue: sansArchive });
    renderPage("/projets/7/documents?fichier=pdf");
    await dossierAffiche("Docs & fichiers");
    const liste = screen.getByRole("combobox", { name: "Type de fichier" });
    expect([...liste.querySelectorAll("option")].map((o) => o.textContent)).toEqual(["Tous les types", "PDF"]);
    expect(titres()).toEqual(["Bilan 2026.pdf"]);
    cleanup();
    renderPage("/projets/7/documents?fichier=xyz");
    await dossierAffiche("Docs & fichiers");
    expect(titres()).toHaveLength(7);
  });

  it("filtre sans résultat : on le dit", async () => {
    stub({ vue: sansArchive });
    renderPage("/projets/7/documents/103?type=documents");
    await dossierAffiche("Administratif");
    expect(screen.getAllByText("Aucun élément ne correspond à ce filtre.").length).toBeGreaterThan(0);
  });

  it("zip : jamais demandé, le lien passe par la porte /ouvrir et ramène à l'écran React", async () => {
    stub({ vue: sansArchive });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger ce dossier" })).toHaveAttribute("href", "/ouvrir/recording/100?geste=telecharger");
  });

  it("zip : en préparation, on le dit ; prêt, le lien télécharge ; disparu, on le prépare à nouveau", async () => {
    stub({ vue: { ...sansArchive, archive: { state: "preparing", file: null } } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByText("L'archive de ce dossier est en préparation…")).toBeInTheDocument();
    // Comme en v1, « Télécharger ce dossier » reste visible à côté de l'état.
    expect(screen.getByRole("link", { name: "Télécharger ce dossier" })).toHaveAttribute("href", "/ouvrir/recording/100?geste=telecharger");
    cleanup();
    stub({ vue: { ...sansArchive, archive: { state: "ready", file: { filename: "docs.zip", byte_size: 2048, download_url: "https://exemple.org/zip/signe" } } } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger l'archive (2 Ko)" })).toHaveAttribute("href", "https://exemple.org/zip/signe");
    expect(screen.getByRole("link", { name: "Préparer une nouvelle archive" })).toHaveAttribute("href", "/ouvrir/recording/100?geste=telecharger");
    cleanup();
    stub({ vue: { ...sansArchive, archive: { state: "missing", file: null } } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Préparer à nouveau l'archive de ce dossier" })).toBeInTheDocument();
  });

  it("un dossier s'ouvre en place : son contenu se charge, l'ouverture est enregistrée, replier la défait", async () => {
    const appels = stub({ vue: sansArchive });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const bouton = screen.getByRole("button", { name: "Ouvrir le dossier Plans" });
    expect(bouton).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(bouton);
    expect(await screen.findByText("Plan de plantation")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Replier le dossier Plans" })).toHaveAttribute("aria-expanded", "true");
    await waitFor(() => expect(patchs(appels)).toHaveLength(1));
    expect(patchs(appels)[0]).toMatchObject({ url: expect.stringContaining("/vaults/101/expansion"), hub: "2", body: { open: true } });
    fireEvent.click(screen.getByRole("button", { name: "Replier le dossier Plans" }));
    await waitFor(() => expect(screen.queryByText("Plan de plantation")).not.toBeInTheDocument());
    await waitFor(() => expect(patchs(appels)[1]?.body).toEqual({ open: false }));
  });

  it("un dossier ouvert et vide le dit ; ceux que j'avais ouverts le restent au chargement", async () => {
    stub({ vue: { ...sansArchive, open_folder_ids: [103] } });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(await screen.findByText("Ce dossier est vide.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Replier le dossier Administratif" })).toHaveAttribute("aria-expanded", "true");
  });

  it("garder les dossiers ouverts : la case ouvre tout et part au serveur ; replier un dossier éteint le réglage", async () => {
    const appels = stub({ vue: sansArchive });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const case_ = screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" });
    fireEvent.click(case_);
    await waitFor(() => expect(screen.getByRole("button", { name: "Replier le dossier Plans" })).toBeInTheDocument());
    expect(screen.getByRole("button", { name: "Replier le dossier Administratif" })).toBeInTheDocument();
    await waitFor(() => expect(patchs(appels)[0]).toMatchObject({ url: expect.stringContaining("/vault_folders/keep_open"), body: { keep_open: true } }));
    fireEvent.click(screen.getByRole("button", { name: "Replier le dossier Plans" }));
    await waitFor(() => expect(screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" })).not.toBeChecked());
    expect(screen.getByRole("button", { name: "Replier le dossier Administratif" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ouvrir le dossier Plans" })).toBeInTheDocument();
  });

  it("refus du serveur : le réglage revient à son état et l'erreur est dite", async () => {
    stub({ vue: sansArchive, refusExpansion: true });
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    fireEvent.click(screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" }));
    await waitFor(() => expect(screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" })).not.toBeChecked());
    expect(screen.getByText("Impossible de changer ce réglage.")).toBeInTheDocument();
  });

  it("un dossier sans sous-dossier : pas de case « Garder les dossiers ouverts »", async () => {
    stub({ vue: sansArchive });
    renderPage("/projets/7/documents/103");
    await dossierAffiche("Administratif");
    expect(screen.queryByRole("checkbox", { name: "Garder les dossiers ouverts" })).not.toBeInTheDocument();
  });
});

describe("outils du coffre", () => {
  it("taille et type de fichier", () => {
    expect(taille(1)).toBe("1 octet");
    expect(taille(900)).toBe("900 octets");
    expect(taille(1536)).toBe("1,5 Ko");
    expect(taille(3 * 1024 ** 3)).toBe("3 Go");
    expect(genreDeFichier("plan.PDF")).toBe("Fichier PDF");
    expect(genreDeFichier("notes")).toBe("Fichier");
    expect(genreDeFichier(null)).toBe("Fichier");
  });

  it("tri par nom sans données de locale : accents et casse ignorés", () => {
    const l = (id: number, title: string) => ({ type: "dossier" as const, r: dossier(id, title, 100, 1) });
    const t: Tri = "nom";
    expect(trier([l(1, "été"), l(2, "Automne"), l(3, "hiver")], t).map((x) => x.r.title)).toEqual(["Automne", "été", "hiver"]);
  });

  it("remonter : jusqu'à une racine du projet, sinon null", async () => {
    const lire = (id: number) => Promise.resolve(MAILLONS[id] as Maillon);
    expect(await remonter(ARCHIVES, [100], 7, lire)).toEqual({ racine: 100, ancetres: [RACINE, PLANS] });
    expect(await remonter(RACINE, [100], 7, lire)).toEqual({ racine: 100, ancetres: [] });
    expect(await remonter(DOSSIERS[700] as Maillon, [100], 7, lire)).toBeNull();
    expect(await remonter(DOSSIERS[600] as Maillon, [100], 7, lire)).toBeNull();
  });
});

describe("zip d'une sélection, rangement à la main et dépôt de fichiers", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const ouvrirSelection = async (o: Options = {}) => {
    const appels = stub(o);
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Sélectionner" }));
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    return appels;
  };
  const archives = (appels: { url: string; method: string; body?: Record<string, unknown> }[]) => appels.filter((a) => a.url.endsWith("/my/projects/7/vaults/100/archive"));
  const rangements = (appels: { url: string; method: string; body?: Record<string, unknown> }[]) => appels.filter((a) => a.url.endsWith("/vaults/100/reorder"));

  it("« Télécharger en zip » : la sélection part à l'API, la préparation est annoncée", async () => {
    const appels = await ouvrirSelection();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Notes brutes" }));
    fireEvent.click(screen.getByRole("button", { name: "Télécharger en zip" }));
    expect(await screen.findByText("L'archive de 2 éléments est en préparation : son lien apparaîtra dans ce dossier.")).toBeInTheDocument();
    expect(archives(appels)[0]!).toMatchObject({ method: "POST", hub: null, body: { ids: [202, 205] } });
  });

  it("zip sans sélection : l'erreur est dite, rien ne part ; refus du serveur : en role=alert", async () => {
    const appels = await ouvrirSelection({ refusZip: true });
    fireEvent.click(screen.getByRole("button", { name: "Télécharger en zip" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis au moins un élément.");
    expect(archives(appels)).toHaveLength(0);
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Télécharger en zip" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("L'archive n'a pas pu être demandée. Réessaie."));
  });

  it("rangés à la main : Descendre réordonne, part à l'API avec le hub, et le focus reste sur le bouton", async () => {
    const appels = stub();
    renderPage("/projets/7/documents?tri=manuel");
    await dossierAffiche("Docs & fichiers");
    const descendre = screen.getByRole("button", { name: "Descendre Bilan 2026.pdf" });
    expect(descendre).toHaveClass("min-h-11");
    descendre.focus();
    fireEvent.click(descendre);
    await waitFor(() => expect(titres()[0]).toBe("Compte rendu de visite"));
    expect(titres().slice(0, 2)).toEqual(["Compte rendu de visite", "Bilan 2026.pdf"]);
    expect(rangements(appels)[0]!).toMatchObject({ method: "PATCH", hub: "2", body: { ids: [201, 202, 101, 203, 205, 103, 204] } });
    await waitFor(() => expect(screen.getByRole("button", { name: "Descendre Bilan 2026.pdf" })).toHaveFocus());
    expect(await screen.findByText("« Bilan 2026.pdf » rangé en position 2 sur 7.")).toBeInTheDocument();

    const monter = screen.getByRole("button", { name: "Monter Bilan 2026.pdf" });
    monter.focus();
    fireEvent.click(monter);
    await waitFor(() => expect(titres()[0]).toBe("Bilan 2026.pdf"));
    await waitFor(() => expect(screen.getByRole("button", { name: "Monter Bilan 2026.pdf" })).toHaveFocus());
    expect(rangements(appels)).toHaveLength(2);
  });

  it("rangés à la main : la première ligne ne monte pas, rien ne part", async () => {
    const appels = stub();
    renderPage("/projets/7/documents?tri=manuel");
    await dossierAffiche("Docs & fichiers");
    const monter = screen.getByRole("button", { name: "Monter Bilan 2026.pdf" });
    expect(monter).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(monter);
    expect(rangements(appels)).toHaveLength(0);
  });

  it("rangés à la main : une ligne glissée sur une autre prend sa place", async () => {
    const appels = stub();
    renderPage("/projets/7/documents?tri=manuel");
    await dossierAffiche("Docs & fichiers");
    const lignes = () => [...document.querySelectorAll<HTMLElement>("li[data-type]")];
    const transfert = { types: [] as string[], data: {} as Record<string, string>, setData(t: string, v: string) { this.types.push(t); this.data[t] = v; }, effectAllowed: "", dropEffect: "" };
    const source = lignes().find((l) => l.textContent?.includes("Notes brutes"))!;
    const cible = lignes().find((l) => l.textContent?.includes("Bilan 2026.pdf"))!;
    fireEvent.dragStart(source, { dataTransfer: transfert });
    fireEvent.dragOver(cible, { dataTransfer: transfert });
    fireEvent.drop(cible, { dataTransfer: transfert });
    await waitFor(() => expect(rangements(appels)).toHaveLength(1));
    expect(rangements(appels)[0]!.body).toMatchObject({ ids: [205, 202, 201, 101, 203, 103, 204] });
  });

  it("rangement refusé : l'ordre revient et l'erreur est dite", async () => {
    stub({ refusRangement: true });
    renderPage("/projets/7/documents?tri=manuel");
    await dossierAffiche("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Descendre Bilan 2026.pdf" }));
    expect(await screen.findByText("Impossible de ranger « Bilan 2026.pdf ». L'ordre n'a pas changé.")).toBeInTheDocument();
    await waitFor(() => expect(titres()[0]).toBe("Bilan 2026.pdf"));
  });

  it("pas de boutons Monter / Descendre hors du tri « Rangés à la main »", async () => {
    stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    expect(screen.queryByRole("button", { name: /^Monter / })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Descendre / })).not.toBeInTheDocument();
  });

  it("des fichiers déposés sur la liste partent comme « Envoyer des fichiers » (project_upload) ; la zone s'encadre au survol", async () => {
    const appels = stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    const zone = screen.getByTestId("depot-liste");
    const fichier = new File(["x"], "plan.pdf", { type: "application/pdf" });
    const transfert = { types: ["Files"], files: [fichier], dropEffect: "" };
    fireEvent.dragEnter(zone, { dataTransfer: transfert });
    expect(screen.getByText("Dépose les fichiers pour les envoyer dans ce dossier")).toBeInTheDocument();
    fireEvent.drop(zone, { dataTransfer: transfert });
    expect(screen.queryByText("Dépose les fichiers pour les envoyer dans ce dossier")).not.toBeInTheDocument();
    expect(await screen.findByText("1 fichier ajouté.")).toBeInTheDocument();
    const { envoyerFichier } = await import("../../api/envoiDirect");
    expect(envoyerFichier).toHaveBeenCalledWith(fichier, expect.objectContaining({ hubId: 2, usage: "project_upload" }));
    expect(appels.find((a) => a.url.endsWith("/my/projects/7/uploads"))!).toMatchObject({ method: "POST", body: { vault_id: 100, signed_ids: ["signe-1"] } });
  });

  it("un glissé qui n'est pas un fichier n'allume pas la zone", async () => {
    stub();
    renderPage("/projets/7/documents");
    await dossierAffiche("Docs & fichiers");
    fireEvent.dragEnter(screen.getByTestId("depot-liste"), { dataTransfer: { types: ["text/plain"] } });
    expect(screen.queryByText("Dépose les fichiers pour les envoyer dans ce dossier")).not.toBeInTheDocument();
  });

  it("lecture seule : ni zip de sélection, ni Monter / Descendre, ni zone de dépôt", async () => {
    const appels = stub({ fiche: { writable: false } });
    renderPage("/projets/7/documents?tri=manuel");
    await dossierAffiche("Docs & fichiers");
    expect(screen.queryByRole("button", { name: "Sélectionner" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Monter / })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Descendre / })).not.toBeInTheDocument();
    expect(screen.queryByTestId("depot-liste")).not.toBeInTheDocument();
    const premiere = document.querySelector("li[data-type]")!;
    fireEvent.drop(premiere, { dataTransfer: { types: ["Files"], files: [new File(["x"], "plan.pdf")] } });
    expect(appels.filter((a) => a.url.endsWith("/uploads"))).toHaveLength(0);
  });
});
