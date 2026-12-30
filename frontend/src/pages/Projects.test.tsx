import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { MyProjects, Project } from "../api/myProjects";
import type { RowFolder } from "../api/projectFolders";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const it_y_to_two_days = new Date(Date.now() - 2 * 86_400_000).toISOString();

const project = (id: number, name: string, extra: Partial<Project> = {}): Project => ({
  id, name, hub_id: 1, folder_id: null, kind: "Standard", kind_key: "circle", featured: false, ouvert: false, pole: null, resume: null, archived: false, hq: false,
  member: true, starred: false, read_only: false,
  membres: [{ id: 2, name: "Julie" }, { id: 3, name: "Tom" }, { id: 4, name: "Zoé" }], membres_total: 5,
  derniere_activite: it_y_to_two_days, nouveau: false, ...extra,
});

const MINE: MyProjects = {
  vue: "miens",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  types: [{ key: "circle", label: "Standard" }, { key: "design", label: "Design" }],
  dossiers: [],
  accueil: { qg: [], mis_en_avant: [], actifs: [], modeles: [], recents: [] },
  projets: [
    project(1, "Verger des Sources", { starred: true, pole: { key: "academy", label: "Academy", color: "#b01a19" } }),
    project(2, "Forêt comestible d'Erpent", { nouveau: true, resume: "Plantation participative au printemps." }),
    project(3, "Coordination Europe", { hub_id: 2 }),
    project(4, "Ancien chantier", { archived: true }),
  ],
};

const ALL: MyProjects = {
  ...MINE,
  vue: "tous",
  projets: [...MINE.projets, project(5, "Pépinière-école", { member: false, read_only: true })],
};

const FOLDERS: RowFolder[] = [
  { id: 11, hub_id: 1, name: "Vergers", icon: "🍎", color: "#6d7a00", projets_total: 2 },
  { id: 12, hub_id: 2, name: "Europe", icon: null, color: "#5b5781", projets_total: 1 },
];

const adminOf = (...hubs: { id: number; name: string }[]) => ({ me: { ...ME.me, hubs: hubs.map((h) => ({ ...h, role: "admin", default: h.id === 1 })) } });

function stub(answers: { me?: typeof ME; mine?: MyProjects | null; all?: MyProjects; dossiers?: RowFolder[] } = {}) {
  const calls: { url: string; method: string; hub: string | null; body?: unknown }[] = [];
  // Des copies : épingler change l'état du « serveur », jamais celui des autres tests.
  const mine = answers.mine === undefined ? structuredClone(MINE) : answers.mine;
  const all = structuredClone(answers.all ?? ALL);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      calls.push({ url, method: init.method ?? "GET", hub: headers["X-Hub-Id"] ?? null, body: init.body ? JSON.parse(String(init.body)) : undefined });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(answers.me ?? ME), { status: 200 }));
      if (url.endsWith("/my/folders")) return Promise.resolve(new Response(JSON.stringify({ my_folders: { dossiers: answers.dossiers ?? [] } }), { status: 200 }));
      if (url.endsWith("/folders") && init.method === "POST") return Promise.resolve(new Response(JSON.stringify({ folder: { id: 13, name: "Nouveau" } }), { status: 201 }));
      if (url.endsWith("/filing")) {
        const id = Number(url.match(/projects\/(\d+)\/filing/)?.[1]);
        const body = init.body ? JSON.parse(String(init.body)) : {};
        for (const list of [mine?.projets ?? [], all.projets]) for (const p of list) if (p.id === id) p.folder_id = body.folder_id === "" ? null : body.folder_id;
        return Promise.resolve(new Response(JSON.stringify({}), { status: 200 }));
      }
      if (url.includes("/star")) {
        const id = Number(url.match(/projects\/(\d+)\/star/)?.[1]);
        for (const list of [mine?.projets ?? [], all.projets]) for (const p of list) if (p.id === id) p.starred = init.method === "PATCH";
        return Promise.resolve(new Response(JSON.stringify({}), { status: 200 }));
      }
      const data = url.includes("view=tous") ? all : mine;
      if (!data) return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ my_projects: data }), { status: 200 }));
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

describe("Projets", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("mes projets par défaut : épinglés en tête, les autres dessous, l'archivé replié", async () => {
    const calls = stub();
    renderPage("/projects");
    const pinned = await screen.findByRole("region", { name: "Épinglés" });
    expect(calls.some((a) => a.url.endsWith("/my/projects?view=miens"))).toBe(true);
    expect(within(pinned).getByRole("link", { name: "Verger des Sources" })).toHaveAttribute("href", "/projects/1");
    expect(within(pinned).getByText("Academy")).toBeInTheDocument();
    const other = screen.getByRole("region", { name: "Les autres" });
    expect(within(other).getByRole("link", { name: "Forêt comestible d'Erpent" })).toBeInTheDocument();
    expect(within(other).queryByText("Verger des Sources")).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Mes projets" })).toHaveAttribute("aria-pressed", "true");
    // Content-sized Mes/Tous control (not stretched by the flex-col page).
    expect(screen.getByRole("group", { name: "Projets affichés" })).toHaveClass("w-fit", "self-start");
    // Three cards per row from lg (not only xl), so ~900 px content already shows three columns.
    expect(within(pinned).getByRole("list")).toHaveClass("sm:grid-cols-2", "lg:grid-cols-3");
    expect(within(other).getByRole("list")).toHaveClass("lg:grid-cols-3");
    expect(screen.getByText("Projets archivés").closest("details")).not.toHaveAttribute("open");
    expect(screen.getByRole("link", { name: /Gérer les projets archivés/ }).getAttribute("href")).toBe("/projects/archives?hub=1");
    expect(screen.getByRole("link", { name: "Nouveau projet" })).toHaveAttribute("href", "/projects/new");
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).not.toBeInTheDocument();
  });

  it("le point nouveau se dit aussi aux lecteurs d'écran, et les membres sont nommés", async () => {
    stub();
    renderPage("/projects");
    await screen.findByRole("region", { name: "Les autres" });
    expect(screen.getByText("(du nouveau depuis ta dernière visite)")).toBeInTheDocument();
    expect(screen.getAllByRole("img", { name: "Membres : Julie, Tom, Zoé et 2 autres" }).length).toBeGreaterThan(0);
    expect(screen.getAllByText("A bougé il y a 2 jours").length).toBeGreaterThan(0);
  });

  it("épingler part avec le hub du projet", async () => {
    const calls = stub();
    renderPage("/projects");
    fireEvent.click(await screen.findByRole("button", { name: "Épingler Coordination Europe" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/3/star") && a.method === "PATCH" && a.hub === "2")).toBe(true));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Coordination Europe épinglé."));
    // La carte a rejoint les épinglés, et le focus l'a suivie.
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getByRole("region", { name: "Épinglés" })).getByRole("button", { name: "Désépingler Coordination Europe" })));
    fireEvent.click(screen.getByRole("button", { name: "Désépingler Verger des Sources" }));
    await waitFor(() => expect(calls.some((a) => a.url.endsWith("/projects/1/star") && a.method === "DELETE" && a.hub === "1")).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Épingler Verger des Sources" })));
    // Une annonce d'épingle ne masque pas ce que dit ensuite un filtre.
    fireEvent.click(within(screen.getByRole("group", { name: "Hubs affichés" })).getByRole("button", { name: "Semisto Catalunya" }));
    expect(screen.getByRole("status")).toHaveTextContent(/^Vue filtrée\./);
  });

  it("tous les projets : la vue part dans la requête, lecture seule marquée, pas d'épingle hors de mes projets", async () => {
    const calls = stub();
    renderPage("/projects?view=tous");
    const card = (await screen.findByRole("link", { name: "Pépinière-école" })).closest("li")!;
    expect(calls.some((a) => a.url.endsWith("/my/projects?view=tous"))).toBe(true);
    expect(within(card).getByText("Lecture seule")).toBeInTheDocument();
    const mine = screen.getByRole("link", { name: "Forêt comestible d'Erpent" }).closest("li")!;
    expect(within(mine).getByText("Membre")).toBeInTheDocument();
    expect(within(card).queryByRole("button", { name: /pingler/ })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Tous les projets" })).toHaveAttribute("aria-pressed", "true");
  });

  it("le filtre de hub dit que la vue est filtrée", async () => {
    stub();
    renderPage("/projects");
    await screen.findByRole("region", { name: "Les autres" });
    expect(screen.queryByRole("searchbox", { name: "Chercher un projet" })).not.toBeInTheDocument();
    expect(screen.getByText("Semisto Catalunya", { selector: "li span" })).toBeInTheDocument();
    fireEvent.click(within(screen.getByRole("group", { name: "Hubs affichés" })).getByRole("button", { name: "Semisto Catalunya" }));
    expect(screen.queryByText("Coordination Europe")).not.toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Vue filtrée. 3 projets.");
    fireEvent.click(screen.getByRole("button", { name: "Tout afficher" }));
    expect(screen.getByText("Coordination Europe")).toBeInTheDocument();
  });

  it("aucun projet à moi : on propose de voir tous les projets", async () => {
    stub({ mine: { ...MINE, hubs: [{ id: 1, name: "Semisto Wallonie" }], projets: [] } });
    renderPage("/projects");
    expect(await screen.findByText("Tu ne fais encore partie d'aucun projet.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Voir tous les projets" })).toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Hubs affichés" })).not.toBeInTheDocument();
  });

  it("l'état vide de l'accueil v1 : la phrase du design et le geste « Nouveau projet »", async () => {
    stub({ mine: { ...MINE, hubs: [{ id: 1, name: "Semisto Wallonie" }], projets: [] } });
    renderPage("/projects");
    const empty = await screen.findByTestId("home-empty");
    expect(within(empty).getByText(/Un projet, c'est là que vit le travail d'un chantier, d'une formation ou d'une saison/)).toBeInTheDocument();
    expect(within(empty).getByRole("link", { name: /Nouveau projet/ })).toHaveAttribute("href", "/projects/new");
  });

  it("dit quand la liste ne charge pas", async () => {
    stub({ mine: null });
    renderPage("/projects");
    expect(await screen.findByText("Impossible de charger les projets.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
  it("la rangée « Dossiers » : un lien par dossier vers sa page, avec le hub ; la pastille de hub filtre aussi les dossiers", async () => {
    stub({ dossiers: FOLDERS });
    renderPage("/projects");
    const row = await screen.findByRole("region", { name: "Dossiers" });
    const orchards = within(row).getByRole("link", { name: /Vergers/ });
    expect(orchards).toHaveAttribute("href", "/projects/folders/11?hub=1");
    expect(orchards).toHaveTextContent("2 projets");
    expect(within(row).getByRole("link", { name: /Europe/ })).toHaveAttribute("href", "/projects/folders/12?hub=2");
    expect(within(row).getByRole("link", { name: /Europe/ })).toHaveTextContent("1 projet · Semisto Catalunya");

    fireEvent.click(await screen.findByRole("button", { name: "Semisto Catalunya" }));
    await waitFor(() => expect(within(screen.getByRole("region", { name: "Dossiers" })).queryByRole("link", { name: /Europe/ })).toBeNull());
    expect(within(screen.getByRole("region", { name: "Dossiers" })).getByRole("link", { name: /Vergers/ })).toBeInTheDocument();
  });

  it("sans dossier, pas de rangée", async () => {
    stub();
    renderPage("/projects");
    await screen.findByRole("heading", { name: "Épinglés" });
    expect(screen.queryByRole("region", { name: "Dossiers" })).toBeNull();
  });

  it("« Nouveau dossier » : absent pour un membre, et limité aux hubs que j'administre", async () => {
    stub();
    renderPage("/projects");
    await screen.findByRole("region", { name: "Épinglés" });
    expect(screen.queryByRole("button", { name: "Nouveau dossier" })).toBeNull();
    cleanup();

    stub({ me: adminOf(MINE.hubs[0]!) });
    renderPage("/projects");
    fireEvent.click(await screen.findByRole("button", { name: "Nouveau dossier" }));
    const form = screen.getByRole("form", { name: "Nouveau dossier" });
    expect(within(form).queryByRole("combobox", { name: "Hub du dossier" })).toBeNull();
  });

  it("« Nouveau dossier » : le nom est obligatoire (erreur sur le champ), le hub se choisit dans une liste qui se cherche, le dossier créé prend le focus", async () => {
    const calls = stub({ dossiers: FOLDERS, me: adminOf(...MINE.hubs) });
    renderPage("/projects");
    const open = await screen.findByRole("button", { name: "Nouveau dossier" });
    expect(open).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(open);
    const form = screen.getByRole("form", { name: "Nouveau dossier" });
    const name = within(form).getByRole("textbox", { name: "Nom du dossier" });
    await waitFor(() => expect(document.activeElement).toBe(name));

    fireEvent.click(within(form).getByRole("button", { name: "Créer le dossier" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Donne un nom au dossier.");
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(name).toHaveAccessibleDescription("Donne un nom au dossier.");
    expect(document.activeElement).toBe(name);
    expect(calls.some((a) => a.method === "POST")).toBe(false);

    const hub = within(form).getByRole("combobox", { name: "Hub du dossier" });
    fireEvent.click(hub);
    fireEvent.click(await within(form).findByRole("option", { name: "Semisto Catalunya" }));
    fireEvent.change(name, { target: { value: "  Pépinière  " } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Icône du dossier (emoji)" }), { target: { value: " 🌱 " } });
    fireEvent.click(within(form).getByRole("button", { name: "Créer le dossier" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/folders", hub: "2", body: { name: "Pépinière", icon: "🌱" } }));
    await waitFor(() => expect(screen.queryByRole("form", { name: "Nouveau dossier" })).toBeNull());
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Dossier « Nouveau » créé.")).toBe(true));
  });

  it("ranger dans un dossier : liste cherchable des dossiers du hub, PATCH /filing avec le hub du projet, annonce, focus rendu au bouton", async () => {
    const calls = stub({ dossiers: FOLDERS });
    renderPage("/projects");
    const trigger = await screen.findByRole("button", { name: "Ranger Forêt comestible d'Erpent dans un dossier" });
    expect(trigger).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(trigger);
    const panel = screen.getByRole("group", { name: "Ranger Forêt comestible d'Erpent dans un dossier" });
    const field = within(panel).getByRole("combobox", { name: "Dossier" });
    await waitFor(() => expect(document.activeElement).toBe(field));
    expect(field).toHaveValue("Sans dossier");
    fireEvent.click(field);
    // Les dossiers d'un autre hub ne sont pas offerts.
    expect(within(panel).queryByRole("option", { name: "Europe" })).toBeNull();
    fireEvent.change(field, { target: { value: "verg" } });
    fireEvent.click(await within(panel).findByRole("option", { name: "Vergers" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/projects/2/filing"))).toMatchObject({ method: "PATCH", hub: "1", body: { folder_id: 11 } }));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Forêt comestible d'Erpent rangé dans le dossier Vergers."));
    await waitFor(() => expect(screen.queryByRole("group", { name: /Ranger Forêt/ })).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Ranger Forêt comestible d'Erpent dans un dossier" })));
  });

  it("sortir d'un dossier : « Sans dossier » envoie un folder_id vide ; Échap referme et rend le focus", async () => {
    const mine = structuredClone(MINE);
    mine.projets[1]!.folder_id = 11;
    const calls = stub({ dossiers: FOLDERS, mine });
    renderPage("/projects");
    fireEvent.click(await screen.findByRole("button", { name: "Ranger Forêt comestible d'Erpent dans un dossier" }));
    const panel = screen.getByRole("group", { name: "Ranger Forêt comestible d'Erpent dans un dossier" });
    const field = within(panel).getByRole("combobox", { name: "Dossier" });
    expect(field).toHaveValue("Vergers");
    fireEvent.keyDown(panel, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("group", { name: /Ranger Forêt/ })).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Ranger Forêt comestible d'Erpent dans un dossier" })));
    fireEvent.click(screen.getByRole("button", { name: "Ranger Forêt comestible d'Erpent dans un dossier" }));
    fireEvent.click(within(screen.getByRole("group", { name: /Ranger Forêt/ })).getByRole("combobox", { name: "Dossier" }));
    fireEvent.click(await screen.findByRole("option", { name: "Sans dossier" }));
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/projects/2/filing"))).toMatchObject({ body: { folder_id: "" } }));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Forêt comestible d'Erpent sorti de son dossier."));
  });

  it("pas de « Ranger dans… » sur un projet archivé, en lecture seule, ou sans dossier dans son hub", async () => {
    stub({ dossiers: [FOLDERS[1]!] });
    renderPage("/projects?view=tous");
    await screen.findByRole("link", { name: "Pépinière-école" });
    expect(screen.queryByRole("button", { name: /Ranger Pépinière-école/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Ranger Ancien chantier/ })).toBeNull();
    // Le hub 1 n'a aucun dossier : rien à proposer à ses projets ; Europe est du hub 2.
    expect(screen.queryByRole("button", { name: /Ranger Verger des Sources/ })).toBeNull();
    expect(screen.getByRole("button", { name: "Ranger Coordination Europe dans un dossier" })).toBeInTheDocument();
  });

  it("glisser un projet sur un dossier du même hub le range ; « Sans dossier » apparaît pendant le geste", async () => {
    const mine = structuredClone(MINE);
    mine.projets[1]!.folder_id = 11;
    const calls = stub({ dossiers: FOLDERS, mine });
    renderPage("/projects");
    const card = (await screen.findByRole("link", { name: "Forêt comestible d'Erpent" })).closest("li")!;
    const data = { setData: vi.fn(), effectAllowed: "", dropEffect: "" };
    expect(screen.queryByTestId("zone-sans-dossier")).toBeNull();
    fireEvent.dragStart(card, { dataTransfer: data });
    const zone = await screen.findByTestId("zone-sans-dossier");
    // Un dossier d'un autre hub n'accepte pas le projet.
    fireEvent.drop(screen.getByRole("link", { name: /^Europe/ }), { dataTransfer: data });
    expect(calls.some((a) => a.url.endsWith("/filing"))).toBe(false);
    fireEvent.drop(zone, { dataTransfer: data });
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/projects/2/filing"))).toMatchObject({ hub: "1", body: { folder_id: "" } }));
    await waitFor(() => expect(screen.queryByTestId("zone-sans-dossier")).toBeNull());
  });

  it("glisser un projet sur la carte d'un dossier", async () => {
    const calls = stub({ dossiers: FOLDERS });
    renderPage("/projects");
    const card = (await screen.findByRole("link", { name: "Forêt comestible d'Erpent" })).closest("li")!;
    const data = { setData: vi.fn(), effectAllowed: "", dropEffect: "" };
    fireEvent.dragStart(card, { dataTransfer: data });
    fireEvent.drop(await screen.findByRole("link", { name: /Vergers/ }), { dataTransfer: data });
    await waitFor(() => expect(calls.find((a) => a.url.endsWith("/projects/2/filing"))).toMatchObject({ body: { folder_id: 11 } }));
  });

  it("les dossiers s'affichent alphabétiquement (fr), sans boutons de réordonnancement", async () => {
    const folders: RowFolder[] = [
      { id: 11, hub_id: 1, name: "Vergers", icon: null, color: "#6d7a00", projets_total: 2 },
      { id: 13, hub_id: 1, name: "Pépinière", icon: null, color: "#6d7a00", projets_total: 1 },
      { id: 12, hub_id: 2, name: "Europe", icon: null, color: "#5b5781", projets_total: 1 },
    ];
    stub({ dossiers: folders });
    renderPage("/projects");
    const row = await screen.findByTestId("home-folders");
    // Europe, Pépinière, Vergers, regardless of API order; no ← → controls.
    expect(within(row).getAllByRole("link").map((a) => a.getAttribute("data-folder"))).toEqual(["12", "13", "11"]);
    expect(screen.queryByRole("button", { name: /Avancer le dossier/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Reculer le dossier/ })).toBeNull();
  });

  // --- L'accueil v1 (`projects#index`) : QG, mis en avant, modèles (personnes actives → Accueil `/`) ---

  const QG = project(20, "QG Semisto", { hq: true, membres: [{ id: 2, name: "Julie Dupont" }], membres_total: 9, kind: "Quartier général", kind_key: "hq" });
  const BEFORE = project(21, "Academy", { featured: true, pole: { key: "academy", label: "Academy", color: "#b01a19" } });

  const WITH_HOME: MyProjects = {
    ...MINE,
    projets: [...MINE.projets, QG, BEFORE],
    accueil: {
      qg: [QG],
      mis_en_avant: [BEFORE],
      actifs: [{ hub_id: 1, total: 14, personnes: [{ id: 2, name: "Julie Dupont" }, { id: 3, name: "Tom Lambert" }] }],
      modeles: [{ id: 30, name: "Modèle verger", hub_id: 1 }, { id: 31, name: "Modèle catalan", hub_id: 2 }],
      recents: [],
    },
  };

  it("l'accueil : le bandeau du QG, les projets mis en avant et les modèles coiffent mes projets, sans doublon dans les listes", async () => {
    stub({ mine: structuredClone(WITH_HOME) });
    renderPage("/projects");
    const banner = await screen.findByTestId("home-hq-band");
    expect(banner).toHaveAttribute("href", "/projects/20");
    // Au-dessus du QG, l'encart qui dit que les projets s'archivent.
    const callout = screen.getByTestId("projets-archivage");
    expect(callout).toHaveTextContent("Les projets sont en cours d'archivage. Ils ne seront plus utilisés.");
    expect(callout.compareDocumentPosition(banner) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(within(banner).getByText("Accessible à toutes et tous · Semisto Wallonie")).toBeInTheDocument();
    expect(within(banner).getByRole("img", { name: "Membres : Julie Dupont et 8 autres" })).toBeInTheDocument();
    const before = screen.getByTestId("home-featured");
    expect(within(before).getByTestId("featured-project-21")).toHaveAttribute("href", "/projects/21");
    expect(within(before).getByText("Pôle")).toBeInTheDocument();
    // Personnes actives live on Accueil (`/`), not on this page.
    expect(screen.queryByTestId("home-active-people")).not.toBeInTheDocument();
    // Ni le QG ni le projet mis en avant ne reviennent dans la grille.
    const other = screen.getByRole("region", { name: "Les autres" });
    expect(within(other).queryByRole("link", { name: "QG Semisto" })).not.toBeInTheDocument();
    expect(within(other).queryByRole("link", { name: "Academy" })).not.toBeInTheDocument();
    const templates = screen.getByRole("region", { name: "Créer à partir d'un modèle" });
    expect(within(templates).getByRole("link", { name: /Utiliser « Modèle verger »/ })).toHaveAttribute("href", "/projects/new?hub=1&template=30");
    expect(within(templates).getByRole("link", { name: /Utiliser « Modèle catalan »/ })).toHaveAttribute("href", "/projects/new?hub=2&template=31");
  });

  it("l'accueil : le filtre de hub retire aussi les bandeaux de ce hub", async () => {
    stub({ mine: structuredClone(WITH_HOME) });
    renderPage("/projects");
    await screen.findByTestId("home-hq-band");
    fireEvent.click(within(screen.getByRole("group", { name: "Hubs affichés" })).getByRole("button", { name: "Semisto Wallonie" }));
    expect(screen.queryByTestId("home-hq-band")).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Utiliser « Modèle verger »/ })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: /Utiliser « Modèle catalan »/ })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Tout afficher" }));
    expect(screen.getByTestId("home-hq-band")).toBeInTheDocument();
    expect(screen.getByTestId("home-featured")).toBeInTheDocument();
  });

  it("l'accueil : sans QG, sans mis en avant ni modèle, rien de ces blocs ; les personnes actives non plus (elles sont sur `/`)", async () => {
    stub();
    renderPage("/projects");
    await screen.findByRole("region", { name: "Les autres" });
    for (const id of ["home-hq-band", "home-featured", "home-active-people"]) expect(screen.queryByTestId(id)).not.toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Créer à partir d'un modèle" })).not.toBeInTheDocument();
  });

  it("l'annuaire : mes projets restent en tête dans leur groupe", async () => {
    const all: MyProjects = {
      ...WITH_HOME,
      vue: "tous",
      dossiers: [{ id: 11, hub_id: 1, name: "Vergers", icon: null }],
      projets: [
        project(1, "Zone humide", { folder_id: 11 }),
        project(2, "Allée des noyers", { folder_id: 11, member: false, read_only: true }),
        project(3, "Bosquet", { folder_id: 11, member: false, read_only: true }),
      ],
    };
    stub({ all });
    renderPage("/projects?view=tous");
    const group = await screen.findByRole("region", { name: /Vergers/ });
    const links = within(group).getAllByRole("link").map((a) => a.textContent);
    expect(links.indexOf("Zone humide")).toBeLessThan(links.indexOf("Allée des noyers"));
    expect(links.indexOf("Zone humide")).toBeLessThan(links.indexOf("Bosquet"));
  });

  it("l'annuaire : « Tous les projets » range par dossier (alphabétique fr) puis par type, avec le compte, sans bandeaux", async () => {
    const all: MyProjects = {
      ...WITH_HOME,
      vue: "tous",
      dossiers: [
        { id: 11, hub_id: 1, name: "Vergers", icon: "🍎" },
        { id: 13, hub_id: 1, name: "Dossier vide", icon: null },
        { id: 12, hub_id: 2, name: "Europe", icon: null },
      ],
      projets: [
        project(1, "Verger des Sources", { folder_id: 11 }),
        project(2, "Forêt comestible d'Erpent", { folder_id: 11 }),
        project(3, "Coordination Europe", { hub_id: 2, folder_id: 12 }),
        project(5, "Pépinière-école", { member: false, read_only: true, kind: "Design", kind_key: "design" }),
        project(6, "Haie de Ciney", { member: false, ouvert: true }),
        project(4, "Ancien chantier", { archived: true }),
      ],
    };
    stub({ all });
    renderPage("/projects?view=tous");
    await screen.findByRole("link", { name: "Pépinière-école" });
    const groups = screen.getAllByTestId("annuaire-groupe");
    // Europe before Vergers (alpha fr), regardless of API order; empty folder omitted.
    expect(groups.map((g) => g.getAttribute("data-group"))).toEqual(["folder-12", "folder-11", "kind-circle", "kind-design"]);
    const orchards = screen.getByRole("region", { name: /Vergers/ });
    expect(orchards).toHaveTextContent("🍎");
    expect(orchards).toHaveTextContent("(2)");
    expect(within(orchards).getByRole("link", { name: "Forêt comestible d'Erpent" })).toBeInTheDocument();
    expect(screen.getByRole("region", { name: /Europe · Semisto Catalunya/ })).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: /Dossier vide/ })).not.toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: /Standard/ })).getByRole("link", { name: "Haie de Ciney" })).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: /Design/ })).getByRole("link", { name: "Pépinière-école" })).toBeInTheDocument();
    // Le badge de l'annuaire dit ce que le projet est pour moi : membre, ouvert à tous, lecture seule.
    const hedge = screen.getByRole("link", { name: "Haie de Ciney" }).closest("li")!;
    expect(within(hedge).getByText("Ouvert à tous")).toBeInTheDocument();
    expect(within(hedge).queryByText("Lecture seule")).not.toBeInTheDocument();
    expect(within(screen.getByRole("link", { name: "Pépinière-école" }).closest("li")!).getByText("Lecture seule")).toBeInTheDocument();
    expect(within(screen.getByRole("link", { name: "Verger des Sources" }).closest("li")!).getByText("Membre")).toBeInTheDocument();
    // L'archivé reste replié, ni QG ni bandeaux dans l'annuaire.
    expect(screen.getByText("Projets archivés").closest("details")).not.toHaveAttribute("open");
    expect(screen.queryByTestId("home-hq-band")).not.toBeInTheDocument();
    expect(screen.queryByTestId("home-featured")).not.toBeInTheDocument();
  });
});
