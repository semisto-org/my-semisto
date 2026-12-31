import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { surface, type ReaderView, type Draft, type FolderContent, type Folder, type VaultItem, type ProjectRecord, type Crumb } from "../../api/documents";
import type { MyProjects } from "../../api/myProjects";
import { fileKind, size, sortBy, type Sort } from "./Documents";
import { waitFocus } from "../../test/waitFor";

// Les octets d'un fichier déposé ne partent pas dans ces tests : l'envoi direct
// rend un `signed_id`, le reste du chemin (POST /my/projects/:id/uploads) est réel.
vi.mock("../../api/directUpload", async (importOriginal) => ({
  ...(await importOriginal<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn(async () => "signe-1"),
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

const days = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString();

const PROJECTS: MyProjects = {
  view: "all",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  types: [], folders: [], home: { qg: [], featured: [], active: [], templates: [], recent: [] },
  projects: [
    {
      id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, folder_id: null, kind: "Standard", kind_key: "circle", featured: false, opened: false, pole: null, digest: null, archived: false, hq: false,
      member: true, starred: false, read_only: false, members: [], members_total: 0, last_activity: days(1), new_item: false,
    },
  ],
};

const RECORD: ProjectRecord = {
  id: 7, name: "Forêt comestible d'Erpent", status: "active", writable: true,
  tools: [
    { id: 1, kind: "message_board", name: "Le fil", enabled: true, root_recording_id: 50 },
    { id: 2, kind: "todoset", name: "À faire", enabled: true, root_recording_id: 60 },
    { id: 3, kind: "vault", name: "Docs & fichiers", enabled: true, root_recording_id: 100 },
  ],
};

const base = (id: number, title: string, parent: number | null, age: number, position: number | null = null) => ({
  id, title, bucket_id: 7, parent_id: parent, position, created_at: days(age), updated_at: days(age),
});
const folder = (id: number, title: string, parent: number | null, age: number, position: number | null = null): Folder => ({
  ...base(id, title, parent, age, position), recordable_type: "Vault",
});
const content = (d: Folder, folders: Folder[] = [], items: VaultItem[] = []): FolderContent => ({ ...d, folders, items });

const ROOT = folder(100, "Docs & fichiers", null, 30);
const PLANS = folder(101, "Plans", 100, 20, 3);
const ADMIN = folder(103, "Administratif", 100, 1, 6);
const ARCHIVES = folder(102, "Archives", 101, 15);

// L'ordre du serveur (« par type ») : dossiers puis documents, fichiers, liens.
const ITEMS: VaultItem[] = [
  { ...base(201, "Compte rendu de visite", 100, 2, 2), recordable_type: "Document" },
  { ...base(202, "Bilan 2026.pdf", 100, 10, 1), recordable_type: "Upload", caption: "Version signée", file: { filename: "Bilan 2026.pdf", content_type: "application/pdf", byte_size: 2_516_582 } },
  { ...base(205, "Notes brutes", 100, 4, 5), recordable_type: "Upload", caption: null, file: { filename: "notes", content_type: "application/octet-stream", byte_size: 900 } },
  { ...base(203, "Tableau des semis", 100, 5, 4), recordable_type: "CloudLink", cloud_link: { url: "https://docs.example.org/tableau", service: null } },
  { ...base(204, "Lien douteux", 100, 6, null), recordable_type: "CloudLink", cloud_link: { url: "javascript:alert(1)", service: null } },
];

const FOLDERS: Record<number, FolderContent> = {
  100: content(ROOT, [PLANS, ADMIN], ITEMS),
  101: content(PLANS, [ARCHIVES], [{ ...base(301, "Plan de plantation", 101, 3), recordable_type: "Document" }]),
  102: content(ARCHIVES),
  103: content(ADMIN),
  // Un dossier d'un autre projet, et un dossier de ce projet hors de tout coffre connu.
  600: content({ ...folder(600, "Ailleurs", 650, 1), bucket_id: 8 }),
  700: content(folder(700, "Égaré", 701, 1)),
  // Un second coffre du projet.
  900: content(folder(900, "Archives du chantier", null, 40)),
};

const LINKS: Record<number, Crumb> = {
  100: ROOT, 101: PLANS, 102: ARCHIVES, 103: ADMIN, 650: { ...folder(650, "Racine voisine", null, 1), bucket_id: 8 },
  701: folder(701, "Sans racine", null, 1), 900: folder(900, "Archives du chantier", null, 40),
};

const DRAFTS: Draft[] = [
  { id: 41, kind: "document", title: "Compte rendu de juin", body: "<div>Premières <strong>lignes</strong></div>", publish_at: null, scheduled: false, destination_id: 100 },
  { id: 42, kind: "document", title: "", body: "<div>Ailleurs</div>", publish_at: null, scheduled: false, destination_id: 101 },
  { id: 43, kind: "message", title: "Un message", body: "<div>Non</div>", publish_at: null, scheduled: false, destination_id: 100 },
];

type Options = {
  record_sheet?: Partial<ProjectRecord>;
  truncated?: boolean;
  panne?: { time: number };
  refusal?: string;
  view?: ReaderView;
  expansionRefusal?: boolean;
  zipRefusal?: boolean;
  filingRefusal?: boolean;
};

function stub(o: Options = {}) {
  const calls: { url: string; hub: string | null; method: string; body?: Record<string, unknown> }[] = [];
  const record = { ...structuredClone(RECORD), ...structuredClone(o.record_sheet ?? {}) };
  // L'ordre rangé à la main, tenu comme le ferait le serveur.
  const positions = new Map<number, number>();
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      calls.push({ url, hub: headers["X-Hub-Id"] ?? null, method: init.method ?? "GET", body: init.body ? JSON.parse(init.body as string) : undefined });
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      const absent = () => Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      if (url.endsWith("/me")) return ok(ME);
      if (/\/my\/projects\/7\/vaults\/\d+\/archive$/.test(url)) {
        if (o.zipRefusal) return Promise.resolve(new Response(JSON.stringify({ error: { code: "boom" } }), { status: 500 }));
        const body = JSON.parse(init.body as string) as { ids: number[] };
        return Promise.resolve(new Response(JSON.stringify({ bulk_action: "download", count: body.ids.length, archive: { state: "preparing" } }), { status: 202 }));
      }
      if (url.endsWith("/my/projects/7/uploads")) return ok({ uploads: [{ id: 900, title: "plan.pdf" }], failures: [] });
      if (/\/vaults\/\d+\/reorder$/.test(url)) {
        if (o.filingRefusal) return Promise.resolve(new Response(JSON.stringify({ error: { code: "read_only_project" } }), { status: 403 }));
        (JSON.parse(init.body as string) as { ids: number[] }).ids.forEach((id, i) => positions.set(id, i));
        return Promise.resolve(new Response(null, { status: 204 }));
      }
      if (url.includes("/my/projects")) return ok({ my_projects: structuredClone(PROJECTS) });
      if (url.endsWith("/projects/7")) return ok({ project: record });
      if (url.endsWith("/drafts")) return ok({ drafts: structuredClone(DRAFTS) });
      if (/\/vaults\/\d+\/bulk$/.test(url)) {
        if (o.refusal) return Promise.resolve(new Response(JSON.stringify({ error: { code: o.refusal } }), { status: 403 }));
        const body = JSON.parse(init.body as string) as { bulk_action: string; ids: number[] };
        return ok({ bulk_action: body.bulk_action, count: body.ids.length });
      }
      if (/\/vaults\/\d+\/expansion$/.test(url) || url.endsWith("/vault_folders/keep_open")) {
        if (o.expansionRefusal) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
        return Promise.resolve(new Response(url.endsWith("keep_open") ? JSON.stringify({ keep_folders_open: true }) : null, { status: url.endsWith("keep_open") ? 200 : 204 }));
      }
      const v = /\/vaults\/(\d+)$/.exec(url);
      if (v) {
        if (o.panne && o.panne.time > 0) {
          o.panne.time -= 1;
          return Promise.resolve(new Response("{}", { status: 500 }));
        }
        const d = FOLDERS[Number(v[1])];
        const range = (x: FolderContent): FolderContent => ({
          ...x,
          folders: x.folders.map((f) => ({ ...f, position: positions.get(f.id) ?? f.position })),
          items: x.items.map((f) => ({ ...f, position: positions.get(f.id) ?? f.position })),
        });
        return d ? ok({ vault: structuredClone(range(d)), truncated: !!o.truncated, ...(o.view ? { view: structuredClone(o.view) } : {}) }) : absent();
      }
      const r = /\/recordings\/(\d+)$/.exec(url);
      if (r && LINKS[Number(r[1])]) return ok({ recording: structuredClone(LINKS[Number(r[1])]) });
      return absent();
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const titles = () => [...document.querySelectorAll("li[data-type] p a")].map((a) => a.textContent);
const posterFolder = (name: string) => screen.findByRole("heading", { level: 2, name: name });

describe("Documents d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la racine : en-tête, onglets nommés comme les outils, éléments typés, tout avec le hub du projet", async () => {
    const calls = stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const h1 = screen.getByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(within(h1.closest("header") as HTMLElement).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projects");
    const tabs = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(tabs).getByRole("link", { name: "Le fil" })).toHaveAttribute("href", "/projects/7/messages");
    expect(within(tabs).getByRole("link", { name: "À faire" })).toHaveAttribute("href", "/projects/7/tasks");
    expect(within(tabs).getByText("Docs & fichiers")).toHaveAttribute("aria-current", "page");
    expect(within(tabs).queryByRole("link", { name: "Activité" })).toBeNull();
    expect(within(tabs).getAllByRole("link").map((l) => l.textContent).slice(0, 2)).toEqual(["Accueil du projet", "Le fil"]);

    // Un seul dossier lu, sans `recursive`, et tout part avec le hub du projet
    // (l'accueil du projet, qui donne les onglets, se résout sans hub comme son écran).
    const contents = calls.filter((a) => /\/(projects\/7|vaults|recordings|drafts)/.test(a.url) && !a.url.endsWith("/home"));
    expect(contents.every((a) => a.hub === "2")).toBe(true);
    expect(calls.some((a) => a.url.endsWith("/vaults/100"))).toBe(true);
    expect(calls.some((a) => a.url.includes("recursive"))).toBe(false);

    expect(screen.getByRole("link", { name: "Plans" })).toHaveAttribute("href", "/projects/7/documents/101");
    expect(screen.getByRole("link", { name: "Compte rendu de visite" })).toHaveAttribute("href", "/projects/7/documents/document/201");
    expect(screen.getByRole("link", { name: "Bilan 2026.pdf" })).toHaveAttribute("href", "/projects/7/documents/file/202");
    expect(screen.getByRole("link", { name: "Tableau des semis" })).toHaveAttribute("href", "/projects/7/documents/link/203");

    const folders = [...document.querySelectorAll('li[data-type="Vault"] p:nth-of-type(2)')].map((p) => p.firstChild?.textContent);
    expect(folders).toEqual(["Dossier", "Dossier"]);
    expect(screen.queryByText(/élément/)).not.toBeInTheDocument();
    expect(screen.getByText(/^Fichier PDF · 2,4 Mo/)).toBeInTheDocument();
    expect(screen.getByText("Version signée")).toBeInTheDocument();
    expect(screen.getByText(/^Fichier · 900 octets/)).toBeInTheDocument();
    expect(screen.getByText(/^Lien cloud · docs\.example\.org/)).toBeInTheDocument();

    const external = screen.getByRole("link", { name: "Ouvrir le lien Tableau des semis (nouvel onglet)" });
    expect(external).toHaveAttribute("href", "https://docs.example.org/tableau");
    expect(external).toHaveAttribute("target", "_blank");
    expect(external).toHaveAttribute("rel", "noopener noreferrer");
    expect(screen.queryByRole("link", { name: /Ouvrir le lien Lien douteux/ })).not.toBeInTheDocument();

    // Plus de renvoi à l'ancienne version au bas d'un dossier : les gestes groupés y sont.
    expect(screen.queryByRole("link", { name: "Ouvrir dans l'ancienne version" })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Sélectionner" })).toBeInTheDocument();
    expect(screen.queryByRole("navigation", { name: "Dossiers" })).not.toBeInTheDocument();
    expect(screen.queryByText("Lecture seule")).not.toBeInTheDocument();
  });

  it("le menu « + Nouveau » : les quatre écrans v2, dans ce dossier ; la racine ne se renomme pas", async () => {
    stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const toggle = screen.getByText("Nouveau", { selector: "summary" });
    expect(toggle).toHaveAccessibleName("Nouveau dans ce dossier");
    const menu = toggle.closest("details") as HTMLElement;
    expect(within(menu).getByRole("link", { name: "Document" })).toHaveAttribute("href", "/projects/7/documents/new?folder=100");
    expect(within(menu).getByRole("link", { name: "Lien cloud" })).toHaveAttribute("href", "/projects/7/documents/links/new?folder=100");
    expect(within(menu).getByRole("link", { name: "Fichiers" })).toHaveAttribute("href", "/projects/7/documents/files/new?folder=100");
    expect(within(menu).getByRole("link", { name: "Dossier" })).toHaveAttribute("href", "/projects/7/documents/folders/new?folder=100");
    expect(within(menu).getAllByRole("link")).toHaveLength(4);
    expect(screen.queryByRole("link", { name: /^Renommer ou déplacer/ })).not.toBeInTheDocument();
  });

  it("le menu se ferme à Échap et rend le focus à son bouton", async () => {
    stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const toggle = screen.getByText("Nouveau", { selector: "summary" });
    const menu = toggle.closest("details") as HTMLDetailsElement;
    menu.open = true;
    const document_ = within(menu).getByRole("link", { name: "Document" });
    document_.focus();
    fireEvent.keyDown(document_, { key: "Escape" });
    expect(menu.open).toBe(false);
    expect(document.activeElement).toBe(toggle);
  });

  it("le menu se ferme quand le focus le quitte, ou sur un clic dehors", async () => {
    stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const toggle = screen.getByText("Nouveau", { selector: "summary" });
    const menu = toggle.closest("details") as HTMLDetailsElement;
    menu.open = true;
    const link = within(menu).getByRole("link", { name: "Lien cloud" });
    link.focus();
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
    const calls = stub();
    renderPage("/projects/7/documents/102");
    await posterFolder("Archives");
    const thread = screen.getByRole("navigation", { name: "Dossiers" });
    expect(within(thread).getByRole("link", { name: "Docs & fichiers" })).toHaveAttribute("href", "/projects/7/documents");
    expect(within(thread).getByRole("link", { name: "Plans" })).toHaveAttribute("href", "/projects/7/documents/101");
    expect(within(thread).getByText("Archives")).toHaveAttribute("aria-current", "page");
    expect(calls.some((a) => a.url.endsWith("/recordings/101"))).toBe(true);
    expect(calls.some((a) => a.url.endsWith("/recordings/100"))).toBe(true);
    expect(screen.getByText("Ce dossier est vide.")).toBeInTheDocument();
    const menu = screen.getByText("Nouveau", { selector: "summary" }).closest("details") as HTMLElement;
    expect(within(menu).getByRole("link", { name: "Document" })).toHaveAttribute("href", "/projects/7/documents/new?folder=102");
    expect(screen.getByRole("link", { name: "Renommer ou déplacer ce dossier" })).toHaveAttribute("href", "/projects/7/documents/folder/102/edit");
  });

  it.each<[string, string[]]>([
    ["", ["Plans", "Administratif", "Compte rendu de visite", "Bilan 2026.pdf", "Notes brutes", "Tableau des semis", "Lien douteux"]],
    ["?sort=name", ["Administratif", "Plans", "Compte rendu de visite", "Bilan 2026.pdf", "Notes brutes", "Lien douteux", "Tableau des semis"]],
    ["?sort=recent", ["Administratif", "Plans", "Compte rendu de visite", "Notes brutes", "Bilan 2026.pdf", "Tableau des semis", "Lien douteux"]],
    ["?sort=manual", ["Bilan 2026.pdf", "Compte rendu de visite", "Plans", "Tableau des semis", "Notes brutes", "Administratif", "Lien douteux"]],
  ])("tri %s, lu dans l'URL", async (query, expected) => {
    stub();
    renderPage(`/projects/7/documents${query}`);
    await posterFolder("Docs & fichiers");
    expect(titles()).toEqual(expected);
    const active = { "": "Par type", "?sort=name": "Par nom", "?sort=recent": "Récents", "?sort=manual": "Rangés à la main" }[query] as string;
    expect(screen.getByRole("button", { name: active })).toHaveAttribute("aria-pressed", "true");
  });

  it("le filtre sur le nom, annoncé, et le compte complet quand on le vide", async () => {
    stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const field = screen.getByRole("searchbox", { name: "Filtrer par nom" });
    fireEvent.change(field, { target: { value: "plan" } });
    expect(titles()).toEqual(["Plans"]);
    expect(screen.getByRole("status")).toHaveTextContent("1 élément.");
    fireEvent.change(field, { target: { value: "verger" } });
    expect(screen.getByText(/Aucun élément ne correspond à/, { selector: "p:not([role])" })).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Aucun élément ne correspond à « verger ».");
    fireEvent.change(field, { target: { value: "" } });
    expect(screen.getByRole("status")).toHaveTextContent("7 éléments.");
  });

  it("l'annonce laissée par l'écran d'avant : dite une fois le dossier affiché, focus au titre, puis effacée", async () => {
    stub();
    const router = createMemoryRouter(routes, { initialEntries: [{ pathname: "/projects/7/documents/101", state: { announcement: "Document mis à la corbeille." } }] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await posterFolder("Plans");
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Document mis à la corbeille."));
    await waitFocus("heading", { level: 1 });
    expect(router.state.location.state).toBeNull();
    expect(screen.getByRole("link", { name: "Plan de plantation" })).toHaveAttribute("href", "/projects/7/documents/document/301");
  });

  it("« Continuer la rédaction… » : mes brouillons de document pour ce dossier seulement", async () => {
    stub();
    renderPage("/projects/7/documents");
    const callout = await screen.findByRole("region", { name: "Continuer la rédaction…" });
    expect(within(callout).getByRole("link", { name: "Compte rendu de juin" })).toHaveAttribute("href", "/projects/7/documents/new?folder=100&draft=41");
    expect(within(callout).getByText("Premières lignes")).toBeInTheDocument();
    expect(within(callout).getAllByRole("listitem")).toHaveLength(1);
  });

  it("projet en lecture seule : aucun geste d'écriture", async () => {
    stub({ record_sheet: { writable: false } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.queryByText("Nouveau", { selector: "summary" })).not.toBeInTheDocument();
  });

  it("zip du dossier entier : la demande est cachée au lecteur (la v1 la refuse), présente pour qui écrit", async () => {
    stub({ view: withoutArchive, record_sheet: { writable: false } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.queryByRole("link", { name: "Télécharger ce dossier" })).not.toBeInTheDocument();
    cleanup();
    stub({ view: withoutArchive });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger ce dossier" })).toBeInTheDocument();
  });

  it("zip : le lecteur garde le lien de l'archive prête, sans aucune demande", async () => {
    stub({ view: { ...withoutArchive, archive: { state: "ready", file: { filename: "docs.zip", byte_size: 2048, download_url: "https://exemple.org/zip/signe" } } }, record_sheet: { writable: false } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger l'archive (2 Ko)" })).toHaveAttribute("href", "https://exemple.org/zip/signe");
    expect(screen.queryByRole("link", { name: "Préparer une nouvelle archive" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Télécharger ce dossier" })).not.toBeInTheDocument();
  });

  it("zip : le lecteur voit l'état « en préparation », sans lien de demande", async () => {
    stub({ view: { ...withoutArchive, archive: { state: "preparing", file: null } }, record_sheet: { writable: false } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByText("L'archive de ce dossier est en préparation…")).toHaveAttribute("role", "status");
    expect(screen.queryByRole("link", { name: "Télécharger ce dossier" })).not.toBeInTheDocument();
  });

  it("projet archivé : la pastille, et les gestes restent (la v1 écrit encore)", async () => {
    stub({ record_sheet: { status: "archived" } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByText("Archivé")).toBeInTheDocument();
    expect(screen.queryByText("Lecture seule")).not.toBeInTheDocument();
    expect(screen.getByText("Nouveau", { selector: "summary" })).toBeInTheDocument();
  });

  it("dossier coupé par le serveur : on le dit, sans lien qui bouclerait vers cet écran", async () => {
    stub({ truncated: true });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByText(/La liste est coupée/)).toBeInTheDocument();
    // `/open/recording/:id` renvoie vers cet écran (`LinkV2`) : plus de lien « ancienne version ».
    expect(screen.queryByRole("link", { name: "Tout voir dans l'ancienne version" })).toBeNull();
  });

  it("erreur de chargement : Réessayer recharge et rend le focus au titre", async () => {
    stub({ panne: { time: 3 } });
    renderPage("/projects/7/documents");
    fireEvent.click(await screen.findByRole("button", { name: "Réessayer" }, { timeout: 6000 }));
    await posterFolder("Docs & fichiers");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1 })));
  }, 10_000);

  it("projet introuvable ou d'un hub qui n'est pas le mien", async () => {
    stub();
    renderPage("/projects/99/documents");
    expect(await screen.findByText("Ce projet est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  it.each([
    ["inexistant", 999],
    ["d'un autre projet", 600],
    ["dont la remontée n'atteint aucun coffre du projet", 700],
  ])("dossier %s : introuvable", async (_, id) => {
    stub();
    renderPage(`/projects/7/documents/${id}`);
    expect(await screen.findByText("Ce dossier est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir aux documents" })).toHaveAttribute("href", "/projects/7/documents");
  });

  it("un second coffre du projet : il s'ouvre, l'onglet prend son nom", async () => {
    stub({ record_sheet: { tools: [...RECORD.tools, { id: 9, kind: "vault", name: "Archives", enabled: true, root_recording_id: 900 }] } });
    renderPage("/projects/7/documents/900");
    await posterFolder("Archives du chantier");
    expect(within(screen.getByRole("navigation", { name: "Outils du projet" })).getByText("Archives")).toHaveAttribute("aria-current", "page");
  });

  it("outil Documents désactivé", async () => {
    stub({ record_sheet: { tools: RECORD.tools.map((t) => (t.kind === "vault" ? { ...t, enabled: false } : t)) } });
    renderPage("/projects/7/documents");
    expect(await screen.findByText("Cet outil est désactivé.")).toBeInTheDocument();
  });

  it("pas d'outil Documents, ni Messages : on le dit, et l'onglet absent n'est pas affiché", async () => {
    stub({ record_sheet: { tools: RECORD.tools.filter((t) => t.kind === "todoset") } });
    renderPage("/projects/7/documents");
    expect(await screen.findByText(/Ce projet n'a pas d'outil Documents\./)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Retour au projet" })).toHaveAttribute("href", "/projects/7");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    const tabs = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(tabs).queryByRole("link", { name: "Le fil" })).not.toBeInTheDocument();
    expect(within(tabs).getByRole("link", { name: "À faire" })).toBeInTheDocument();
  });
});

describe("gestes groupés d'un dossier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const open = async () => {
    const calls = stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Sélectionner" }));
    // Le focus arrive sur la barre : on l'attend avant d'agir, comme le ferait une personne.
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    return calls;
  };
  const bulk = (calls: { url: string; method: string; body?: Record<string, unknown> }[]) => calls.filter((a) => a.url.endsWith("/vaults/100/bulk"));

  it("sélectionner : la barre apparaît, le compte est dit, et Annuler rend le focus au bouton", async () => {
    await open();
    const bar = screen.getByRole("region", { name: "Actions sur la sélection" });
    expect(within(bar).getByRole("status")).toHaveTextContent("Aucun élément sélectionné");
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    expect(within(bar).getByRole("status")).toHaveTextContent("1 élément sélectionné");
    fireEvent.click(within(bar).getByRole("button", { name: "Tout sélectionner" }));
    expect(within(bar).getByRole("status")).toHaveTextContent("7 éléments sélectionnés");
    fireEvent.click(within(bar).getByRole("button", { name: "Annuler la sélection" }));
    expect(screen.queryByRole("region", { name: "Actions sur la sélection" })).not.toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
  });

  it("archiver puis renommer : le geste part avec les ids et le hub du projet, le retour est annoncé", async () => {
    const calls = await open();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Archiver" }));
    expect(await screen.findByText("1 élément archivé.")).toBeInTheDocument();
    expect(bulk(calls)[0]!).toMatchObject({ method: "POST", hub: "2", body: { bulk_action: "archive", ids: [202] } });

    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Notes brutes" }));
    const name = screen.getByRole("textbox", { name: "Nouveau nom (1 élément)" });
    fireEvent.change(name, { target: { value: "Notes de terrain" } });
    fireEvent.click(screen.getByRole("button", { name: "Renommer" }));
    expect(await screen.findByText("Élément renommé.")).toBeInTheDocument();
    expect(bulk(calls)[1]!.body).toMatchObject({ bulk_action: "rename", ids: [205], title: "Notes de terrain" });
  });

  it("sans sélection : l'erreur est annoncée et prend le focus, rien ne part", async () => {
    const calls = await open();
    fireEvent.click(screen.getByRole("button", { name: "Archiver" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Choisis au moins un élément.");
    await waitFor(() => expect(document.activeElement).toBe(alert));
    expect(bulk(calls)).toHaveLength(0);
  });

  it("renommer sans nom : l'erreur est rattachée au champ, qui a le focus", async () => {
    const calls = await open();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Notes brutes" }));
    const name = screen.getByRole("textbox", { name: "Nouveau nom (1 élément)" });
    fireEvent.change(name, { target: { value: " " } });
    fireEvent.click(screen.getByRole("button", { name: "Renommer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris le nouveau nom.");
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveFocus();
    expect(name.getAttribute("aria-describedby")).toBe(screen.getByRole("alert").id);
    expect(bulk(calls)).toHaveLength(0);
  });

  it("corbeille : confirmer d'abord, puis le geste part", async () => {
    const calls = await open();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    expect(bulk(calls)).toHaveLength(0);
    await waitFocus("button", { name: "Mettre à la corbeille" });
    fireEvent.click(screen.getAllByRole("button", { name: "Mettre à la corbeille" })[0]!);
    expect(await screen.findByText("1 élément mis à la corbeille.")).toBeInTheDocument();
    expect(bulk(calls)[0]!.body).toMatchObject({ bulk_action: "trash", ids: [202] });
  });

  it("corbeille : Annuler referme la confirmation et rend le focus au bouton « Mettre à la corbeille »", async () => {
    const calls = await open();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Mettre à la corbeille" }));
    const group = await screen.findByRole("group", { name: "Mettre à la corbeille" });
    fireEvent.click(within(group).getByRole("button", { name: "Annuler" }));
    expect(screen.queryByRole("group", { name: "Mettre à la corbeille" })).not.toBeInTheDocument();
    await waitFocus("button", { name: "Mettre à la corbeille" });
    expect(screen.getByRole("button", { name: "Mettre à la corbeille" })).toHaveFocus();
    expect(bulk(calls)).toHaveLength(0);
  });

  it("déplacer vers un sous-dossier choisi dans la liste cherchable", async () => {
    const calls = await open();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    const field = screen.getByRole("combobox", { name: "Dossier de destination" });
    fireEvent.focus(field);
    fireEvent.change(field, { target: { value: "Plans" } });
    fireEvent.click(await screen.findByRole("option", { name: "Plans" }));
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByText("1 élément déplacé.")).toBeInTheDocument();
    expect(bulk(calls)[0]!.body).toMatchObject({ bulk_action: "move", ids: [202], target_folder_id: 101 });
  });

  it("refus du serveur : dit en clair, sans rien annoncer comme fait", async () => {
    const calls = stub({ refusal: "read_only_project" });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Sélectionner" }));
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Archiver" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    expect(screen.queryByText("1 élément archivé.")).not.toBeInTheDocument();
    expect(bulk(calls)).toHaveLength(1);
  });
});

const withoutArchive: ReaderView = { keep_folders_open: false, open_folder_ids: [], archive: { state: "none", file: null } };
const patchs = (calls: ReturnType<typeof stub>) => calls.filter((a) => a.method === "PATCH");

describe("filtres par type, archive et dossiers ouverts", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le type vient de l'URL : ?type=files ne garde que les fichiers, et un bouton le change", async () => {
    stub({ view: withoutArchive });
    renderPage("/projects/7/documents?type=files");
    await posterFolder("Docs & fichiers");
    expect(titles()).toEqual(["Bilan 2026.pdf", "Notes brutes"]);
    expect(screen.getByRole("button", { name: "Fichiers" })).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(screen.getByRole("button", { name: "Dossiers" }));
    await waitFor(() => expect(titles()).toEqual(["Plans", "Administratif"]));
    fireEvent.click(screen.getByRole("button", { name: "Tout" }));
    await waitFor(() => expect(titles()).toHaveLength(7));
  });

  it("le type de fichier : les extensions présentes seulement, ?extension= filtre, une extension inconnue ne filtre rien", async () => {
    stub({ view: withoutArchive });
    renderPage("/projects/7/documents?extension=pdf");
    await posterFolder("Docs & fichiers");
    const list = screen.getByRole("combobox", { name: "Type de fichier" });
    expect([...list.querySelectorAll("option")].map((o) => o.textContent)).toEqual(["Tous les types", "PDF"]);
    expect(titles()).toEqual(["Bilan 2026.pdf"]);
    cleanup();
    renderPage("/projects/7/documents?extension=xyz");
    await posterFolder("Docs & fichiers");
    expect(titles()).toHaveLength(7);
  });

  it("filtre sans résultat : on le dit", async () => {
    stub({ view: withoutArchive });
    renderPage("/projects/7/documents/103?type=documents");
    await posterFolder("Administratif");
    expect(screen.getAllByText("Aucun élément ne correspond à ce filtre.").length).toBeGreaterThan(0);
  });

  it("zip : jamais demandé, le lien passe par la porte /ouvrir et ramène à l'écran React", async () => {
    stub({ view: withoutArchive });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger ce dossier" })).toHaveAttribute("href", "/open/recording/100?intent=download");
  });

  it("zip : en préparation, on le dit ; prêt, le lien télécharge ; disparu, on le prépare à nouveau", async () => {
    stub({ view: { ...withoutArchive, archive: { state: "preparing", file: null } } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByText("L'archive de ce dossier est en préparation…")).toBeInTheDocument();
    // Comme en v1, « Télécharger ce dossier » reste visible à côté de l'état.
    expect(screen.getByRole("link", { name: "Télécharger ce dossier" })).toHaveAttribute("href", "/open/recording/100?intent=download");
    cleanup();
    stub({ view: { ...withoutArchive, archive: { state: "ready", file: { filename: "docs.zip", byte_size: 2048, download_url: "https://exemple.org/zip/signe" } } } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Télécharger l'archive (2 Ko)" })).toHaveAttribute("href", "https://exemple.org/zip/signe");
    expect(screen.getByRole("link", { name: "Préparer une nouvelle archive" })).toHaveAttribute("href", "/open/recording/100?intent=download");
    cleanup();
    stub({ view: { ...withoutArchive, archive: { state: "missing", file: null } } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.getByRole("link", { name: "Préparer à nouveau l'archive de ce dossier" })).toBeInTheDocument();
  });

  it("un dossier s'ouvre en place : son contenu se charge, l'ouverture est enregistrée, replier la défait", async () => {
    const calls = stub({ view: withoutArchive });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const button = screen.getByRole("button", { name: "Ouvrir le dossier Plans" });
    expect(button).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(button);
    expect(await screen.findByText("Plan de plantation")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Replier le dossier Plans" })).toHaveAttribute("aria-expanded", "true");
    await waitFor(() => expect(patchs(calls)).toHaveLength(1));
    expect(patchs(calls)[0]).toMatchObject({ url: expect.stringContaining("/vaults/101/expansion"), hub: "2", body: { open: true } });
    fireEvent.click(screen.getByRole("button", { name: "Replier le dossier Plans" }));
    await waitFor(() => expect(screen.queryByText("Plan de plantation")).not.toBeInTheDocument());
    await waitFor(() => expect(patchs(calls)[1]?.body).toEqual({ open: false }));
  });

  it("un dossier ouvert et vide le dit ; ceux que j'avais ouverts le restent au chargement", async () => {
    stub({ view: { ...withoutArchive, open_folder_ids: [103] } });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(await screen.findByText("Ce dossier est vide.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Replier le dossier Administratif" })).toHaveAttribute("aria-expanded", "true");
  });

  it("garder les dossiers ouverts : la case ouvre tout et part au serveur ; replier un dossier éteint le réglage", async () => {
    const calls = stub({ view: withoutArchive });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const checkbox_ = screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" });
    fireEvent.click(checkbox_);
    await waitFor(() => expect(screen.getByRole("button", { name: "Replier le dossier Plans" })).toBeInTheDocument());
    expect(screen.getByRole("button", { name: "Replier le dossier Administratif" })).toBeInTheDocument();
    await waitFor(() => expect(patchs(calls)[0]).toMatchObject({ url: expect.stringContaining("/vault_folders/keep_open"), body: { keep_open: true } }));
    fireEvent.click(screen.getByRole("button", { name: "Replier le dossier Plans" }));
    await waitFor(() => expect(screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" })).not.toBeChecked());
    expect(screen.getByRole("button", { name: "Replier le dossier Administratif" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Ouvrir le dossier Plans" })).toBeInTheDocument();
  });

  it("refus du serveur : le réglage revient à son état et l'erreur est dite", async () => {
    stub({ view: withoutArchive, expansionRefusal: true });
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    fireEvent.click(screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" }));
    await waitFor(() => expect(screen.getByRole("checkbox", { name: "Garder les dossiers ouverts" })).not.toBeChecked());
    expect(screen.getByText("Impossible de changer ce réglage.")).toBeInTheDocument();
  });

  it("un dossier sans sous-dossier : pas de case « Garder les dossiers ouverts »", async () => {
    stub({ view: withoutArchive });
    renderPage("/projects/7/documents/103");
    await posterFolder("Administratif");
    expect(screen.queryByRole("checkbox", { name: "Garder les dossiers ouverts" })).not.toBeInTheDocument();
  });
});

describe("outils du coffre", () => {
  it("taille et type de fichier", () => {
    expect(size(1)).toBe("1 octet");
    expect(size(900)).toBe("900 octets");
    expect(size(1536)).toBe("1,5 Ko");
    expect(size(3 * 1024 ** 3)).toBe("3 Go");
    expect(fileKind("plan.PDF")).toBe("Fichier PDF");
    expect(fileKind("notes")).toBe("Fichier");
    expect(fileKind(null)).toBe("Fichier");
  });

  it("tri par nom sans données de locale : accents et casse ignorés", () => {
    const l = (id: number, title: string) => ({ type: "dossier" as const, r: folder(id, title, 100, 1) });
    const t: Sort = "name";
    expect(sortBy([l(1, "été"), l(2, "Automne"), l(3, "hiver")], t).map((x) => x.r.title)).toEqual(["Automne", "été", "hiver"]);
  });

  it("remonter : jusqu'à une racine du projet, sinon null", async () => {
    const read = (id: number) => Promise.resolve(LINKS[id] as Crumb);
    expect(await surface(ARCHIVES, [100], 7, read)).toEqual({ root: 100, ancestors: [ROOT, PLANS] });
    expect(await surface(ROOT, [100], 7, read)).toEqual({ root: 100, ancestors: [] });
    expect(await surface(FOLDERS[700] as Crumb, [100], 7, read)).toBeNull();
    expect(await surface(FOLDERS[600] as Crumb, [100], 7, read)).toBeNull();
  });
});

describe("zip d'une sélection, rangement à la main et dépôt de fichiers", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const openSelection = async (o: Options = {}) => {
    const calls = stub(o);
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Sélectionner" }));
    await waitFor(() => expect(document.activeElement).not.toBe(document.body));
    return calls;
  };
  const archives = (calls: { url: string; method: string; body?: Record<string, unknown> }[]) => calls.filter((a) => a.url.endsWith("/my/projects/7/vaults/100/archive"));
  const filings = (calls: { url: string; method: string; body?: Record<string, unknown> }[]) => calls.filter((a) => a.url.endsWith("/vaults/100/reorder"));

  it("« Télécharger en zip » : la sélection part à l'API, la préparation est annoncée", async () => {
    const calls = await openSelection();
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Notes brutes" }));
    fireEvent.click(screen.getByRole("button", { name: "Télécharger en zip" }));
    expect(await screen.findByText("L'archive de 2 éléments est en préparation : son lien apparaîtra dans ce dossier.")).toBeInTheDocument();
    expect(archives(calls)[0]!).toMatchObject({ method: "POST", hub: null, body: { ids: [202, 205] } });
  });

  it("zip sans sélection : l'erreur est dite, rien ne part ; refus du serveur : en role=alert", async () => {
    const calls = await openSelection({ zipRefusal: true });
    fireEvent.click(screen.getByRole("button", { name: "Télécharger en zip" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis au moins un élément.");
    expect(archives(calls)).toHaveLength(0);
    fireEvent.click(screen.getByRole("checkbox", { name: "Sélectionner Bilan 2026.pdf" }));
    fireEvent.click(screen.getByRole("button", { name: "Télécharger en zip" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("L'archive n'a pas pu être demandée. Réessaie."));
  });

  it("rangés à la main : Descendre réordonne, part à l'API avec le hub, et le focus reste sur le bouton", async () => {
    const calls = stub();
    renderPage("/projects/7/documents?sort=manual");
    await posterFolder("Docs & fichiers");
    const moveDown = screen.getByRole("button", { name: "Descendre Bilan 2026.pdf" });
    expect(moveDown).toHaveClass("min-h-11");
    moveDown.focus();
    fireEvent.click(moveDown);
    await waitFor(() => expect(titles()[0]).toBe("Compte rendu de visite"));
    expect(titles().slice(0, 2)).toEqual(["Compte rendu de visite", "Bilan 2026.pdf"]);
    expect(filings(calls)[0]!).toMatchObject({ method: "PATCH", hub: "2", body: { ids: [201, 202, 101, 203, 205, 103, 204] } });
    await waitFor(() => expect(screen.getByRole("button", { name: "Descendre Bilan 2026.pdf" })).toHaveFocus());
    expect(await screen.findByText("« Bilan 2026.pdf » rangé en position 2 sur 7.")).toBeInTheDocument();

    const moveUp = screen.getByRole("button", { name: "Monter Bilan 2026.pdf" });
    moveUp.focus();
    fireEvent.click(moveUp);
    await waitFor(() => expect(titles()[0]).toBe("Bilan 2026.pdf"));
    await waitFor(() => expect(screen.getByRole("button", { name: "Monter Bilan 2026.pdf" })).toHaveFocus());
    expect(filings(calls)).toHaveLength(2);
  });

  it("rangés à la main : la première ligne ne monte pas, rien ne part", async () => {
    const calls = stub();
    renderPage("/projects/7/documents?sort=manual");
    await posterFolder("Docs & fichiers");
    const moveUp = screen.getByRole("button", { name: "Monter Bilan 2026.pdf" });
    expect(moveUp).toHaveAttribute("aria-disabled", "true");
    fireEvent.click(moveUp);
    expect(filings(calls)).toHaveLength(0);
  });

  it("rangés à la main : une ligne glissée sur une autre prend sa place", async () => {
    const calls = stub();
    renderPage("/projects/7/documents?sort=manual");
    await posterFolder("Docs & fichiers");
    const rows = () => [...document.querySelectorAll<HTMLElement>("li[data-type]")];
    const transfer = { types: [] as string[], data: {} as Record<string, string>, setData(t: string, v: string) { this.types.push(t); this.data[t] = v; }, effectAllowed: "", dropEffect: "" };
    const source = rows().find((l) => l.textContent?.includes("Notes brutes"))!;
    const target = rows().find((l) => l.textContent?.includes("Bilan 2026.pdf"))!;
    fireEvent.dragStart(source, { dataTransfer: transfer });
    fireEvent.dragOver(target, { dataTransfer: transfer });
    fireEvent.drop(target, { dataTransfer: transfer });
    await waitFor(() => expect(filings(calls)).toHaveLength(1));
    expect(filings(calls)[0]!.body).toMatchObject({ ids: [205, 202, 201, 101, 203, 103, 204] });
  });

  it("rangement refusé : l'ordre revient et l'erreur est dite", async () => {
    stub({ filingRefusal: true });
    renderPage("/projects/7/documents?sort=manual");
    await posterFolder("Docs & fichiers");
    fireEvent.click(screen.getByRole("button", { name: "Descendre Bilan 2026.pdf" }));
    expect(await screen.findByText("Impossible de ranger « Bilan 2026.pdf ». L'ordre n'a pas changé.")).toBeInTheDocument();
    await waitFor(() => expect(titles()[0]).toBe("Bilan 2026.pdf"));
  });

  it("pas de boutons Monter / Descendre hors du tri « Rangés à la main »", async () => {
    stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    expect(screen.queryByRole("button", { name: /^Monter / })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Descendre / })).not.toBeInTheDocument();
  });

  it("des fichiers déposés sur la liste partent comme « Envoyer des fichiers » (project_upload) ; la zone s'encadre au survol", async () => {
    const calls = stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    const zone = screen.getByTestId("depot-liste");
    const file = new File(["x"], "plan.pdf", { type: "application/pdf" });
    const transfer = { types: ["Files"], files: [file], dropEffect: "" };
    fireEvent.dragEnter(zone, { dataTransfer: transfer });
    expect(screen.getByText("Dépose les fichiers pour les envoyer dans ce dossier")).toBeInTheDocument();
    fireEvent.drop(zone, { dataTransfer: transfer });
    expect(screen.queryByText("Dépose les fichiers pour les envoyer dans ce dossier")).not.toBeInTheDocument();
    expect(await screen.findByText("1 fichier ajouté.")).toBeInTheDocument();
    const { sendFile } = await import("../../api/directUpload");
    expect(sendFile).toHaveBeenCalledWith(file, expect.objectContaining({ hubId: 2, usage: "project_upload" }));
    expect(calls.find((a) => a.url.endsWith("/my/projects/7/uploads"))!).toMatchObject({ method: "POST", body: { vault_id: 100, signed_ids: ["signe-1"] } });
  });

  it("un glissé qui n'est pas un fichier n'allume pas la zone", async () => {
    stub();
    renderPage("/projects/7/documents");
    await posterFolder("Docs & fichiers");
    fireEvent.dragEnter(screen.getByTestId("depot-liste"), { dataTransfer: { types: ["text/plain"] } });
    expect(screen.queryByText("Dépose les fichiers pour les envoyer dans ce dossier")).not.toBeInTheDocument();
  });

  it("lecture seule : ni zip de sélection, ni Monter / Descendre, ni zone de dépôt", async () => {
    const calls = stub({ record_sheet: { writable: false } });
    renderPage("/projects/7/documents?sort=manual");
    await posterFolder("Docs & fichiers");
    expect(screen.queryByRole("button", { name: "Sélectionner" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Monter / })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Descendre / })).not.toBeInTheDocument();
    expect(screen.queryByTestId("depot-liste")).not.toBeInTheDocument();
    const first = document.querySelector("li[data-type]")!;
    fireEvent.drop(first, { dataTransfer: { types: ["Files"], files: [new File(["x"], "plan.pdf")] } });
    expect(calls.filter((a) => a.url.endsWith("/uploads"))).toHaveLength(0);
  });
});
