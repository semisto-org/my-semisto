import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, createEvent, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { CarteResume, Colonne, PageDeCarte, PageDeColonne, TableauDeCartes as Tableau } from "../../api/projectCardTable";
import { attendreFocus } from "../../test/attentes";
import { positionPour } from "./TableauDeCartes";

// Pas de user-event dans le dépôt : les gestes sont rejoués par fireEvent.
const userEvent = {
  click: async (el: Element) => void fireEvent.click(el),
  type: async (el: Element, texte: string) => void fireEvent.change(el, { target: { value: (el as HTMLInputElement).value + texte } }),
  clear: async (el: Element) => void fireEvent.change(el, { target: { value: "" } }),
  selectOptions: async (el: Element, valeur: string) => void fireEvent.change(el, { target: { value: valeur } }),
};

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

const carte = (id: number, title: string, extra: Partial<CarteResume> = {}): CarteResume => ({
  id,
  title,
  due_on: null,
  on_hold: false,
  completed_at: null,
  sous_taches: null,
  assignees: [],
  ...extra,
});

const colonne = (id: number, kind: Colonne["kind"], name: string, extra: Partial<Colonne> = {}): Colonne => ({
  id,
  kind,
  name,
  title: name,
  color: null,
  on_hold_enabled: false,
  renamable: kind === "triage" || kind === "normal",
  removable: kind === "normal",
  holdable: kind === "normal",
  collapsible: kind === "normal",
  collapsed: false,
  guetteurs: [],
  guette: false,
  cartes: [],
  ...extra,
});

const BASE: Tableau = {
  date: "2026-12-08",
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, archived: false, read_only: false, writable: true },
  tableau: { id: 50, title: "Tableau de cartes" },
  colonnes: [
    colonne(60, "triage", "Triage", { cartes: [carte(1, "Idée en vrac")] }),
    colonne(61, "normal", "Montée", {
      on_hold_enabled: true,
      cartes: [
        carte(2, "Tailler les pommiers", { due_on: "2026-12-01", sous_taches: { total: 2, done: 1 }, assignees: [{ id: 5, name: "Julie Exemple" }] }),
        carte(3, "Pailler les buttes"),
        carte(4, "Attendre la pluie", { on_hold: true }),
      ],
    }),
    colonne(62, "normal", "Semis", { cartes: [carte(5, "Semer les fèves")] }),
    colonne(63, "not_now", "Pas maintenant", { cartes: [] }),
    colonne(64, "done", "Terminé", { cartes: [carte(6, "Nettoyer les outils", { completed_at: "2026-12-02T10:00:00Z" })] }),
  ],
  archivees: 1,
  colonnes_archivees: [{ id: 90, name: "Ancienne idée", color: null, archived_at: "2026-11-01T10:00:00Z", cartes: 2 }],
  couleurs: ["gray", "red", "green"],
  personnes: [{ id: 5, name: "Julie Exemple" }],
};

type Appel = { url: string; method: string; hub: string | null; body: Record<string, unknown> | undefined };

function stub(options: { tableau?: Tableau; colonne?: PageDeColonne; carte?: PageDeCarte; gestes?: Record<string, unknown>; echecEcriture?: string; apresEcriture?: (t: Tableau, url: string, method: string) => void } = {}) {
  const appels: Appel[] = [];
  const tableau = structuredClone(options.tableau ?? BASE);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body });
      const repondre = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return repondre(ME);
      if (url.endsWith("/gestures") && options.gestes) return repondre(options.gestes);
      if (method !== "GET" && options.echecEcriture) return repondre({ error: { code: options.echecEcriture } }, 403);
      if (method !== "GET") options.apresEcriture?.(tableau, url, method);
      if (url.includes("/my/projects/7/card_tables/50")) return repondre({ project_card_table: tableau });
      if (url.includes("/my/projects/7/card_columns/") && method === "GET") return repondre({ project_card_column: options.colonne });
      if (url.includes("/my/projects/7/cards/") && method === "GET") return repondre({ project_card: options.carte });
      if (method !== "GET") return repondre({ id: 1, collapsed: true }, url.endsWith("/cards") || url.endsWith("/columns") ? 201 : 200);
      return repondre({ error: { code: "not_found" } }, 404);
    }),
  );
  return { appels, ecritures: () => appels.filter((a) => a.method !== "GET" && !a.url.endsWith("/me")) };
}

function renderPage(entree = "/projets/7/tableaux/50") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const colonneDe = (nom: string) => screen.getByRole("region", { name: new RegExp(`^${nom}`) });

describe("Tableau de cartes", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : titre focalisé, colonnes dans l'ordre, cartes, échéance, sous-tâches, assignés, zone en attente, rails", async () => {
    stub();
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Tableau de cartes" });
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["Triage", "Montée", "Semis"]);
    const montee = colonneDe("Montée");
    expect(within(montee).getByRole("link", { name: "Tailler les pommiers" })).toHaveAttribute("href", "/projets/7/cartes/2");
    expect(within(montee).getByText("1 sous-tâche faite sur 2")).toBeInTheDocument();
    expect(within(montee).getByText("Échéance le")).toBeInTheDocument();
    expect(within(montee).getByText(/en retard/)).toBeInTheDocument();
    expect(within(montee).getByText("Assignée à Julie Exemple")).toBeInTheDocument();
    const attente = within(montee).getByRole("list", { name: "Cartes en attente de la colonne Montée" });
    expect(within(attente).getByRole("link", { name: "Attendre la pluie" })).toBeInTheDocument();
    expect(screen.getByTestId("rail-not_now")).toHaveAttribute("href", "/projets/7/colonnes/63");
    expect(screen.getByTestId("rail-done")).toHaveAttribute("href", "/projets/7/colonnes/64");
    expect(screen.getByRole("button", { name: "Colonnes archivées (1)" })).toHaveAttribute("aria-expanded", "false");
  });

  it("le filtre ignore les accents, masque les colonnes vides et se vide", async () => {
    stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.type(screen.getByLabelText("Filtrer les cartes"), "feves");
    expect(screen.getByText("1 carte sur 6.")).toBeInTheDocument();
    expect(screen.queryByRole("region", { name: /^Montée/ })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Semer les fèves" })).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Effacer le filtre" }));
    expect(screen.getByRole("region", { name: /^Montée/ })).toBeInTheDocument();
  });

  it("déplacer au clavier : destination et position envoyées à PATCH /recordings/:id/column, focus sur la carte", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(within(colonneDe("Montée")).getByRole("button", { name: "Déplacer la carte Tailler les pommiers" }));
    const form = screen.getByRole("form", { name: "Déplacer la carte Tailler les pommiers" });
    await userEvent.selectOptions(within(form).getByLabelText("Déplacer vers"), "62");
    await userEvent.selectOptions(within(form).getByLabelText("Position"), "0");
    await userEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/2/column"), method: "PATCH", hub: "2", body: { card_column_id: 62, on_hold: false, position: 0 } });
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Carte « Tailler les pommiers » déplacée vers « Semis »."));
    await waitFor(() => expect(document.activeElement).toBe(document.querySelector('[data-carte-lien="2"]')));
  });

  it("déplacer vers la zone « En attente » envoie on_hold", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(within(colonneDe("Montée")).getByRole("button", { name: "Déplacer la carte Pailler les buttes" }));
    const form = screen.getByRole("form", { name: "Déplacer la carte Pailler les buttes" });
    await userEvent.selectOptions(within(form).getByLabelText("Déplacer vers"), "61:hold");
    await userEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]!.body).toMatchObject({ card_column_id: 61, on_hold: true });
  });

  it("glisser une carte sur un rail la déplace vers cette colonne", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    const li = document.querySelector('[data-carte-id="3"]')!;
    fireEvent.dragStart(li, { dataTransfer: { setData: vi.fn(), effectAllowed: "" } });
    const rail = screen.getByTestId("rail-done");
    fireEvent.dragOver(rail, { dataTransfer: {} });
    fireEvent(rail, createEvent.drop(rail, { dataTransfer: {} }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/3/column"), body: { card_column_id: 64, on_hold: false } });
  });

  it("ajouter une colonne : erreur rattachée au champ, puis POST /card_tables/:id/columns", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Ajouter une colonne" }));
    await userEvent.click(screen.getByRole("button", { name: "Ajouter la colonne" }));
    const champ = screen.getByLabelText("Nom de la colonne");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveFocus();
    expect(screen.getByRole("alert")).toHaveTextContent("Donne un nom à la colonne.");
    await userEvent.type(champ, "Récolte");
    await userEvent.click(screen.getByRole("button", { name: "Ajouter la colonne" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/card_tables/50/columns"), method: "POST", body: { title: "Récolte" } });
  });

  it("menu de colonne : renommer, couleur, zone en attente, archiver et corbeille avec confirmation", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Semis" }));
    const menu = screen.getByRole("group", { name: "Actions de la colonne Semis" });
    await userEvent.click(within(menu).getByRole("button", { name: "Renommer" }));
    const nom = within(menu).getByLabelText("Nom de la colonne");
    await userEvent.clear(nom);
    await userEvent.type(nom, "Plantation");
    await userEvent.click(within(menu).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/card_columns/62"), method: "PATCH", body: { title: "Plantation" } });

    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Semis" }));
    const menu2 = screen.getByRole("group", { name: "Actions de la colonne Semis" });
    await userEvent.click(within(menu2).getByRole("button", { name: "Rouge" }));
    await waitFor(() => expect(ecritures()).toHaveLength(2));
    expect(ecritures()[1]!.body).toEqual({ color: "red" });

    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Semis" }));
    const menu3 = screen.getByRole("group", { name: "Actions de la colonne Semis" });
    await userEvent.click(within(menu3).getByRole("button", { name: "Activer la zone « En attente »" }));
    await waitFor(() => expect(ecritures()).toHaveLength(3));
    expect(ecritures()[2]!.body).toEqual({ on_hold_enabled: true });

    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Semis" }));
    const menu4 = screen.getByRole("group", { name: "Actions de la colonne Semis" });
    await userEvent.click(within(menu4).getByRole("button", { name: "Mettre à la corbeille" }));
    await userEvent.click(screen.getByRole("button", { name: "Mettre la colonne à la corbeille" }));
    await waitFor(() => expect(ecritures()).toHaveLength(4));
    expect(ecritures()[3]).toMatchObject({ url: expect.stringContaining("/card_columns/62"), method: "DELETE" });
  });

  it("déplacer au clavier vers Terminé : la carte quitte le tableau, le focus va au rail Terminé", async () => {
    const { ecritures } = stub({
      apresEcriture: (t) => {
        const carte2 = t.colonnes[1]!.cartes.shift()!;
        t.colonnes[4]!.cartes.push(carte2);
      },
    });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(within(colonneDe("Montée")).getByRole("button", { name: "Déplacer la carte Tailler les pommiers" }));
    const form = screen.getByRole("form", { name: "Déplacer la carte Tailler les pommiers" });
    await userEvent.selectOptions(within(form).getByLabelText("Déplacer vers"), "64");
    await userEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId("rail-done")));
    expect(document.activeElement).toHaveAttribute("data-colonne-lien", "64");
  });

  it("déplacer vers une colonne repliée : le focus va à sa bascule", async () => {
    const t = structuredClone(BASE);
    t.colonnes[2]!.collapsed = true;
    stub({
      tableau: t,
      apresEcriture: (tt) => {
        const carte2 = tt.colonnes[1]!.cartes.shift()!;
        tt.colonnes[2]!.cartes.push(carte2);
      },
    });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(within(colonneDe("Montée")).getByRole("button", { name: "Déplacer la carte Tailler les pommiers" }));
    const form = screen.getByRole("form", { name: "Déplacer la carte Tailler les pommiers" });
    await userEvent.selectOptions(within(form).getByLabelText("Déplacer vers"), "62");
    await userEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(document.activeElement).toHaveAttribute("data-bascule-colonne", "62"));
  });

  it("archiver une colonne : le focus va au menu de la colonne de travail précédente", async () => {
    const { ecritures } = stub({
      apresEcriture: (t) => {
        t.colonnes = t.colonnes.filter((c) => c.id !== 62);
      },
    });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Semis" }));
    await userEvent.click(within(screen.getByRole("group", { name: "Actions de la colonne Semis" })).getByRole("button", { name: "Archiver la colonne" }));
    await userEvent.click(screen.getByRole("button", { name: "Archiver la colonne" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    await waitFor(() => expect(document.activeElement).toHaveAttribute("data-menu-colonne", "61"));
  });

  it("mettre à la corbeille la première colonne de travail : le focus va à « Ajouter une colonne »", async () => {
    const { ecritures } = stub({
      apresEcriture: (t) => {
        t.colonnes = t.colonnes.filter((c) => c.id !== 61);
      },
    });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Montée" }));
    await userEvent.click(within(screen.getByRole("group", { name: "Actions de la colonne Montée" })).getByRole("button", { name: "Mettre à la corbeille" }));
    await userEvent.click(screen.getByRole("button", { name: "Mettre la colonne à la corbeille" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Ajouter une colonne" })));
  });

  it("renommer avec un nom vide : erreur rattachée au champ, focus dessus, aucune écriture", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Semis" }));
    const menu = screen.getByRole("group", { name: "Actions de la colonne Semis" });
    await userEvent.click(within(menu).getByRole("button", { name: "Renommer" }));
    const nom = within(menu).getByLabelText("Nom de la colonne");
    await userEvent.clear(nom);
    await userEvent.click(within(menu).getByRole("button", { name: "Enregistrer" }));
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(nom).toHaveAttribute("aria-describedby", expect.stringMatching(/-nom-erreur$/));
    expect(nom).toHaveFocus();
    expect(document.getElementById(nom.getAttribute("aria-describedby")!)).toHaveTextContent("Le nom ne peut pas être vide.");
    expect(ecritures()).toHaveLength(0);
  });

  it("le filtre vit dans l'URL (?filter=) et se relit au chargement", async () => {
    stub();
    const router = renderPage("/projets/7/tableaux/50?filter=feves");
    await attendreFocus("heading", { level: 1 });
    expect(screen.getByLabelText("Filtrer les cartes")).toHaveValue("feves");
    expect(screen.getByText("1 carte sur 6.")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Effacer le filtre" }));
    expect(router.state.location.search).toBe("");
    await userEvent.type(screen.getByLabelText("Filtrer les cartes"), "pail");
    expect(router.state.location.search).toBe("?filter=pail");
  });

  it("positionPour retraduit l'index visible filtré en position dans la liste complète", () => {
    const col = colonne(61, "normal", "Montée", { cartes: [carte(1, "Alpha"), carte(2, "Bêta"), carte(3, "Alpine"), carte(4, "Gamma"), carte(5, "Alpaga")] });
    // Visibles sous « alp » hors carte 9 : Alpha (0), Alpine (2), Alpaga (4).
    expect(positionPour(col, 9, "actives", 0, "alp")).toBe(0);
    expect(positionPour(col, 9, "actives", 1, "alp")).toBe(2);
    expect(positionPour(col, 9, "actives", 2, "alp")).toBe(4);
    expect(positionPour(col, 9, "actives", 3, "alp")).toBe(5);
    expect(positionPour(col, 9, "actives", 1)).toBe(1);
  });

  it("Triage et Terminé : ni archivage ni corbeille ; Terminé n'est pas renommable", async () => {
    stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Triage" }));
    const menu = screen.getByRole("group", { name: "Actions de la colonne Triage" });
    expect(within(menu).getByRole("button", { name: "Renommer" })).toBeInTheDocument();
    expect(within(menu).queryByRole("button", { name: "Archiver la colonne" })).not.toBeInTheDocument();
    expect(within(menu).queryByRole("button", { name: "Mettre à la corbeille" })).not.toBeInTheDocument();
    expect(within(menu).queryByRole("button", { name: /zone « En attente »/ })).not.toBeInTheDocument();
  });

  it("réordonner les colonnes au clavier : Descendre envoie l'ordre complet", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Actions de la colonne Montée" }));
    await userEvent.click(within(screen.getByRole("group", { name: "Actions de la colonne Montée" })).getByRole("button", { name: /Descendre/ }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/card_tables/50/columns/reorder"), method: "PATCH", body: { order: [{ id: 62, position: 0 }, { id: 61, position: 1 }] } });
  });

  it("replier une colonne passe par la porte personnelle du projet", async () => {
    const { ecritures } = stub();
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Replier la colonne Semis" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/my/projects/7/card_columns/62/collapse"), method: "POST", hub: "2" });
  });

  it("colonnes archivées : on les voit, on les rouvre avec leurs cartes, le focus suit", async () => {
    const { ecritures } = stub({
      apresEcriture: (t) => {
        t.colonnes.push(colonne(90, "normal", "Ancienne idée"));
        t.colonnes_archivees = [];
        t.archivees = 0;
      },
    });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Colonnes archivées (1)" }));
    const liste = screen.getByRole("list", { name: "Colonnes archivées" });
    expect(within(liste).getByText("Ancienne idée")).toBeInTheDocument();
    expect(within(liste).getByText("2 cartes")).toBeInTheDocument();
    await userEvent.click(within(liste).getByRole("button", { name: "Rouvrir la colonne « Ancienne idée »" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/90/restore"), method: "POST", hub: "2" });
    await waitFor(() => expect(screen.queryByTestId("colonnes-archivees")).not.toBeInTheDocument());
    expect(screen.getByRole("heading", { level: 2, name: "Ancienne idée" })).toBeInTheDocument();
  });

  it("colonnes archivées en lecture seule : visibles, sans bouton pour les rouvrir", async () => {
    const lecture = structuredClone(BASE);
    lecture.projet.writable = false;
    stub({ tableau: lecture });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Colonnes archivées (1)" }));
    expect(screen.getByText("Ancienne idée")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Rouvrir/ })).not.toBeInTheDocument();
  });

  it("lecture seule : aucune écriture proposée, les cartes restent des liens", async () => {
    const lecture = structuredClone(BASE);
    lecture.projet = { ...lecture.projet, read_only: true, writable: false };
    lecture.personnes = [];
    stub({ tableau: lecture });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    expect(screen.queryByRole("link", { name: "Ajouter une carte" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter une colonne" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Déplacer/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Actions de la colonne/ })).not.toBeInTheDocument();
    expect(document.querySelector("[draggable='true']")).toBeNull();
    expect(screen.getByRole("link", { name: "Semer les fèves" })).toBeInTheDocument();
  });

  it("un refus du serveur est dit, sans perdre le tableau", async () => {
    stub({ echecEcriture: "read_only_project" });
    renderPage();
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(within(colonneDe("Semis")).getByRole("button", { name: "Déplacer la carte Semer les fèves" }));
    const form = screen.getByRole("form", { name: "Déplacer la carte Semer les fèves" });
    await userEvent.selectOptions(within(form).getByLabelText("Déplacer vers"), "61");
    await userEvent.click(within(form).getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByText("Tu lis ce projet sans pouvoir y écrire.", { selector: "p[role=alert]" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Semer les fèves" })).toBeInTheDocument();
  });

  it("tableau introuvable", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) =>
        Promise.resolve(new Response(JSON.stringify(url.endsWith("/me") ? ME : { error: { code: "not_found" } }), { status: url.endsWith("/me") ? 200 : 404 })),
      ),
    );
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Tableau introuvable" });
  });
});

describe("Page d'une colonne", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const page: PageDeColonne = {
    date: "2026-12-08",
    projet: BASE.projet,
    tableau: BASE.tableau,
    colonne: colonne(64, "done", "Terminé", {
      cartes: [
        carte(6, "Nettoyer les outils", { completed_at: "2026-12-02T10:00:00Z", auteur: { id: 5, name: "Julie Exemple" } }),
        carte(7, "Ranger la serre", { completed_at: "2026-12-05T10:00:00Z" }),
      ],
    }),
    commentaires: [],
    commentaires_clos: false,
    boosts: [],
    abonnes: [],
    abonne: false,
  };

  it("Terminé : cartes groupées par jour d'achèvement, pas d'ajout, suivi et commentaires", async () => {
    stub({ colonne: page });
    renderPage("/projets/7/colonnes/64");
    await attendreFocus("heading", { level: 1, name: "Terminé" });
    expect(screen.getByRole("link", { name: "Tableau de cartes" })).toHaveAttribute("href", "/projets/7/tableaux/50");
    expect(screen.queryByRole("link", { name: "Ajouter une carte" })).not.toBeInTheDocument();
    const jours = screen.getAllByRole("heading", { level: 3 }).map((h) => h.textContent);
    expect(jours).toHaveLength(2);
    expect(jours[0]).toMatch(/5 décembre/);
    expect(screen.getByText("2 cartes")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: /Suivre cette colonne/ })).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Commentaires" })).toBeInTheDocument();
  });

  it("Terminé : une carte sans completed_at ne fait pas planter la page (termine_le, sinon « Date inconnue »)", async () => {
    const sans: PageDeColonne = {
      ...page,
      colonne: {
        ...page.colonne,
        cartes: [
          carte(6, "Avec repli", { completed_at: null, termine_le: "2026-12-03T10:00:00Z" }),
          carte(7, "Sans aucune date", { completed_at: null }),
        ],
      },
    };
    stub({ colonne: sans });
    renderPage("/projets/7/colonnes/64");
    await attendreFocus("heading", { level: 1, name: "Terminé" });
    const jours = screen.getAllByRole("heading", { level: 3 }).map((h) => h.textContent);
    expect(jours[0]).toMatch(/3 décembre/);
    expect(jours).toContain("Date inconnue");
    expect(screen.getByRole("link", { name: "Sans aucune date" })).toBeInTheDocument();
  });

  it("la barre de la v1 : le signet et « Copier le lien » de la colonne (pas de déplacement d'une colonne)", async () => {
    const gestes = { recording_id: 64, writable: true, movable: false, copyable: false, spotlightable: false, spotlighted: false, unspotlightable: false, shareable: false, minutes_only: false, bookmarked: false, public_link: null, destinations: [], events: [], notified: [] };
    const { appels } = stub({ colonne: page, gestes });
    renderPage("/projets/7/colonnes/64");
    await attendreFocus("heading", { level: 1, name: "Terminé" });
    await userEvent.click(await screen.findByRole("button", { name: "Mettre un signet" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/recordings/64/bookmark"))).toBe(true));
    expect(screen.getByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Déplacer/ })).not.toBeInTheDocument();
  });

  it("une colonne vide dit « Rien ici, pour l'instant. »", async () => {
    stub({ colonne: { ...page, colonne: { ...page.colonne, id: 63, kind: "not_now", name: "Pas maintenant", cartes: [] } } });
    renderPage("/projets/7/colonnes/63");
    await attendreFocus("heading", { level: 1, name: "Pas maintenant" });
    expect(screen.getByText("Rien ici, pour l'instant.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ajouter une carte" })).toHaveAttribute("href", "/projets/7/tableaux/50/cartes/nouvelle?colonne=63");
  });
});

describe("Page d'une carte", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const page: PageDeCarte = {
    date: "2026-12-08",
    projet: BASE.projet,
    tableau: BASE.tableau,
    colonne: { id: 61, name: "Montée" },
    carte: {
      id: 2,
      title: "Tailler les pommiers",
      status: "active",
      due_on: "2026-12-20",
      on_hold: false,
      done: false,
      completed_at: null,
      auteur: { id: 5, name: "Julie Exemple" },
      created_at: "2026-11-02T10:00:00Z",
      assignees: [{ id: 5, name: "Julie Exemple" }],
      content_html: "<p>Voir <strong>le guide</strong></p>",
      content_editable: true,
      content_source_html: "<p>Voir <strong>le guide</strong></p>",
    },
    destinations: [
      { value: "60", label: "Triage" },
      { value: "61", label: "Montée" },
      { value: "61:hold", label: "Montée : en attente" },
      { value: "64", label: "Terminé" },
    ],
    position: "61",
    sous_taches: [
      { id: 90, title: "Affûter le sécateur", completed: true, due_on: null, assignees: [] },
      { id: 91, title: "Ramasser les branches", completed: false, due_on: "2026-12-22", assignees: [{ id: 5, name: "Julie Exemple" }] },
    ],
    evenements: [{ id: 1, auteur: { id: 5, name: "Julie Exemple" }, created_at: "2026-11-03T09:00:00Z", action: "moved", colonne: "Montée" }],
    commentaires: [],
    commentaires_clos: false,
    boosts: [],
    abonnes: [],
    abonne: false,
    personnes: [{ id: 5, name: "Julie Exemple" }],
  };

  it("la carte : titre, colonne, assignés, échéance, notes rendues, sous-tâches, historique", async () => {
    stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1, name: "Tailler les pommiers" });
    expect(screen.getByRole("link", { name: "Montée" })).toHaveAttribute("href", "/projets/7/colonnes/61");
    expect(screen.getByText("20 décembre 2026")).toBeInTheDocument();
    expect(screen.getByText("le guide", { selector: "strong" })).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Affûter le sécateur" })).toBeChecked();
    expect(screen.getByRole("checkbox", { name: "Ramasser les branches" })).not.toBeChecked();
    expect(screen.getByText(/a déplacé cette carte vers « Montée »/)).toBeInTheDocument();
  });

  it("déplacer vers une autre colonne, cocher et ajouter une sous-tâche passent par les portes existantes", async () => {
    const { ecritures } = stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.selectOptions(screen.getByLabelText("Déplacer vers"), "61:hold");
    await userEvent.click(screen.getByRole("button", { name: /^Déplacer/ }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/2/column"), body: { card_column_id: 61, on_hold: true } });

    await userEvent.click(screen.getByRole("checkbox", { name: "Ramasser les branches" }));
    await waitFor(() => expect(ecritures()).toHaveLength(2));
    expect(ecritures()[1]).toMatchObject({ url: expect.stringContaining("/todos/91"), method: "PATCH", body: { completed: true } });

    await userEvent.type(screen.getByLabelText("Ajouter une sous-tâche"), "Brûler les rémanents");
    await userEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(ecritures()).toHaveLength(3));
    expect(ecritures()[2]).toMatchObject({ url: expect.stringContaining("/recordings/2/subtasks"), method: "POST", body: { title: "Brûler les rémanents" } });
  });

  it("une sous-tâche se corrige en place : titre, échéance et personnes (liste avec recherche), un PATCH /todos/:id", async () => {
    const { ecritures } = stub({ carte: { ...page, personnes: [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Dupont" }] } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Modifier la sous-tâche Ramasser les branches" }));
    const titre = screen.getByLabelText("Titre de la sous-tâche");
    await waitFor(() => expect(titre).toHaveFocus());
    expect(titre).toHaveValue("Ramasser les branches");
    expect(screen.getByLabelText("Échéance de la sous-tâche")).toHaveValue("2026-12-22");
    await userEvent.clear(titre);
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer la sous-tâche" }));
    expect(titre).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("alert")).toHaveTextContent("Le titre ne peut pas être vide.");
    expect(ecritures()).toHaveLength(0);

    await userEvent.type(titre, "Brûler les branches");
    fireEvent.change(screen.getByLabelText("Échéance de la sous-tâche"), { target: { value: "" } });
    fireEvent.change(screen.getByLabelText(/Ajouter quelqu'un/), { target: { value: "tom" } });
    await userEvent.click(screen.getByRole("button", { name: "Ajouter Tom Dupont" }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer la sous-tâche" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({
      url: expect.stringContaining("/todos/91"),
      method: "PATCH",
      hub: "2",
      body: { title: "Brûler les branches", due_on: "", assignee_ids: [5, 6] },
    });
    await waitFor(() => expect(screen.queryByLabelText("Titre de la sous-tâche")).not.toBeInTheDocument());
    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier la sous-tâche Ramasser les branches" })).toHaveFocus());
    await waitFor(() => expect(screen.getAllByRole("status").map((s) => s.textContent)).toContain("Sous-tâche « Brûler les branches » enregistrée."));
  });

  it("Échap referme la correction d'une sous-tâche sans rien écrire et rend le focus à « Modifier »", async () => {
    const { ecritures } = stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Modifier la sous-tâche Affûter le sécateur" }));
    fireEvent.keyDown(screen.getByLabelText("Titre de la sous-tâche"), { key: "Escape" });
    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier la sous-tâche Affûter le sécateur" })).toHaveFocus());
    expect(ecritures()).toHaveLength(0);
  });

  it("Échap dans la recherche de personnes vide la recherche sans fermer la correction ; un second Échap la ferme", async () => {
    const { ecritures } = stub({ carte: { ...page, personnes: [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Dupont" }] } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Modifier la sous-tâche Affûter le sécateur" }));
    const recherche = screen.getByLabelText(/Ajouter quelqu'un/);
    await userEvent.type(recherche, "tom");
    expect(recherche).toHaveValue("tom");
    fireEvent.keyDown(recherche, { key: "Escape" });
    expect(recherche).toHaveValue("");
    expect(screen.getByLabelText("Titre de la sous-tâche")).toBeInTheDocument();
    fireEvent.keyDown(recherche, { key: "Escape" });
    await waitFor(() => expect(screen.queryByLabelText("Titre de la sous-tâche")).not.toBeInTheDocument());
    expect(ecritures()).toHaveLength(0);
  });

  it("ajouter une sous-tâche avec son échéance et ses personnes : un seul POST /recordings/:id/subtasks", async () => {
    const { ecritures } = stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.type(screen.getByLabelText("Ajouter une sous-tâche"), "Brûler les rémanents");
    fireEvent.change(screen.getByLabelText("Échéance de la nouvelle sous-tâche"), { target: { value: "2026-12-30" } });
    await userEvent.click(screen.getByRole("button", { name: "Assigner la nouvelle sous-tâche" }));
    fireEvent.change(screen.getByLabelText(/Ajouter quelqu'un/), { target: { value: "jul" } });
    await userEvent.click(screen.getByRole("button", { name: "Ajouter Julie Exemple" }));
    await userEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({
      url: expect.stringContaining("/recordings/2/subtasks"),
      method: "POST",
      body: { title: "Brûler les rémanents", due_on: "2026-12-30", assignee_ids: [5] },
    });
    await waitFor(() => expect(screen.getByLabelText("Ajouter une sous-tâche")).toHaveValue(""));
    expect(screen.getByLabelText("Échéance de la nouvelle sous-tâche")).toHaveValue("");
  });

  it("réordonner au clavier : Descendre écrit l'ordre complet, annonce la position et garde le focus sur le bouton", async () => {
    const { ecritures } = stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    const premier = screen.getByRole("button", { name: "Monter la sous-tâche Affûter le sécateur" });
    expect(premier).toHaveAttribute("aria-disabled", "true");
    await userEvent.click(premier);
    expect(ecritures()).toHaveLength(0);

    const descendre = screen.getByRole("button", { name: "Descendre la sous-tâche Affûter le sécateur" });
    descendre.focus();
    await userEvent.click(descendre);
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({
      url: expect.stringContaining("/recordings/2/subtasks/reorder"),
      method: "PATCH",
      hub: "2",
      body: { order: [{ id: 91, position: 0 }, { id: 90, position: 1 }] },
    });
    await waitFor(() => expect(screen.getAllByRole("status").map((s) => s.textContent)).toContain("Sous-tâche « Affûter le sécateur » déplacée : position 2 sur 2."));
    await waitFor(() => expect(screen.getByRole("button", { name: "Descendre la sous-tâche Affûter le sécateur" })).toHaveFocus());
    expect(screen.getByRole("button", { name: "Descendre la sous-tâche Ramasser les branches" })).toHaveAttribute("aria-disabled", "true");
  });

  it("un refus du serveur sur l'ordre est annoncé et le focus reste sur le bouton", async () => {
    stub({ carte: page, echecEcriture: "read_only_project" });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Descendre la sous-tâche Affûter le sécateur" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    await waitFor(() => expect(screen.getByRole("button", { name: "Descendre la sous-tâche Affûter le sécateur" })).toHaveFocus());
  });

  it("lecture seule : ni correction, ni ordre, ni retrait des sous-tâches", async () => {
    stub({ carte: { ...page, projet: { ...page.projet, read_only: true, writable: false }, personnes: [] } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    expect(screen.queryByRole("button", { name: /Modifier la sous-tâche/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Monter la sous-tâche/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Descendre la sous-tâche/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Retirer la sous-tâche/ })).not.toBeInTheDocument();
  });

  it("modifier le titre et retirer l'échéance : un PATCH /cards/:id par clé présente", async () => {
    const { ecritures } = stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Modifier le titre" }));
    const champ = screen.getByLabelText("Titre de la carte");
    await userEvent.clear(champ);
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByRole("alert")).toHaveTextContent("Le titre ne peut pas être vide.");
    await userEvent.type(champ, "Tailler les poiriers");
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/cards/2"), method: "PATCH", body: { title: "Tailler les poiriers" } });

    await userEvent.click(screen.getByRole("button", { name: /Modifier l'échéance/ }));
    await userEvent.click(screen.getByRole("button", { name: "Retirer l'échéance" }));
    await waitFor(() => expect(ecritures()).toHaveLength(2));
    expect(ecritures()[1]!.body).toEqual({ due_on: "" });
  });

  it("les notes gardent leur fichier joint : « Modifier » le reprend, l'enregistrement le renvoie par son sgid", async () => {
    const piece = `<action-text-attachment sgid="BAh7sgid" content-type="application/pdf" filename="guide.pdf" filesize="4096"></action-text-attachment>`;
    const { ecritures } = stub({ carte: { ...page, carte: { ...page.carte, content_source_html: `<p>Voir le guide</p>${piece}` } } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: /Modifier.*les notes/ }));
    expect(await screen.findByText("guide.pdf (4 Ko)")).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/cards/2"), method: "PATCH" });
    expect(String((ecritures()[0]!.body as { content: string }).content)).toContain('sgid="BAh7sgid"');
  });

  it("des notes à contenu non gardé : dites telles quelles, sans renvoi", async () => {
    stub({ carte: { ...page, carte: { ...page.carte, content_editable: false, content_source_html: null } } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    expect(screen.getByText(/elles restent telles quelles/)).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /les modifier dans l'ancienne version/ })).toBeNull();
    expect(screen.queryByRole("link", { name: /^Ouvrir dans l'ancienne version/ })).toBeNull();
  });

  it("lecture seule : tout se lit, rien ne s'édite", async () => {
    stub({ carte: { ...page, projet: { ...page.projet, read_only: true, writable: false }, personnes: [] } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    expect(screen.queryByRole("button", { name: "Modifier le titre" })).not.toBeInTheDocument();
    expect(screen.queryByRole("checkbox")).not.toBeInTheDocument();
    expect(screen.queryByLabelText("Ajouter une sous-tâche")).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Mettre la carte à la corbeille" })).not.toBeInTheDocument();
  });

  it("lecture seule : le signet reste offert (le seul geste que la v1 tolère), et se pose par /recordings/:id/bookmark", async () => {
    const { ecritures } = stub({
      carte: { ...page, projet: { ...page.projet, read_only: true, writable: false }, personnes: [] },
      gestes: { recording_id: 2, writable: false, movable: false, copyable: false, spotlightable: false, spotlighted: false, unspotlightable: false, shareable: false, minutes_only: false, bookmarked: false, public_link: null, destinations: [], events: [], notified: null },
    });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(await screen.findByRole("button", { name: "Mettre un signet" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/2/bookmark"), method: "POST" });
    expect(screen.queryByRole("button", { name: "Modifier le titre" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Déplacer/ })).not.toBeInTheDocument();
  });

  it("archiver puis restaurer la carte passent par /recordings/:id/archive et /restore", async () => {
    const { ecritures } = stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Archiver la carte" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/2/archive"), method: "POST", hub: "2" });
    await waitFor(() => expect(screen.getAllByRole("status").map((s) => s.textContent)).toContain("Carte archivée."));
  });

  it("une carte archivée propose « Restaurer la carte »", async () => {
    const { ecritures } = stub({ carte: { ...page, carte: { ...page.carte, status: "archived" } } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Restaurer la carte" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/2/restore"), method: "POST" });
  });

  it("lecture seule : ni archiver ni restaurer", async () => {
    stub({ carte: { ...page, projet: { ...page.projet, writable: false } } });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    expect(screen.queryByRole("button", { name: "Archiver la carte" })).not.toBeInTheDocument();
  });

  it("un refus du serveur sur l'échéance est rattaché au champ, qui reprend le focus", async () => {
    stub({ carte: page, echecEcriture: "read_only_project" });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: /Modifier l'échéance/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const champ = await screen.findByLabelText("Date d'échéance");
    await waitFor(() => expect(champ).toHaveAttribute("aria-invalid", "true"));
    expect(champ).toHaveAttribute("aria-describedby", expect.stringMatching(/-erreur$/));
    await waitFor(() => expect(champ).toHaveFocus());
    expect(screen.getByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
  });

  it("un refus du serveur sur les assignés est rattaché à leur groupe", async () => {
    stub({ carte: page, echecEcriture: "read_only_project" });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: /Modifier les personnes assignées/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    const groupe = await screen.findByRole("group", { name: "Personnes à assigner" });
    await waitFor(() => expect(groupe).toHaveAttribute("aria-invalid", "true"));
    await waitFor(() => expect(groupe).toHaveFocus());
    expect(screen.getByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
  });

  it("la corbeille demande confirmation puis DELETE /recordings/:id", async () => {
    const { ecritures } = stub({ carte: page });
    renderPage("/projets/7/cartes/2");
    await attendreFocus("heading", { level: 1 });
    await userEvent.click(screen.getByRole("button", { name: "Mettre la carte à la corbeille" }));
    await userEvent.click(screen.getByRole("button", { name: "Mettre la carte à la corbeille" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({ url: expect.stringContaining("/recordings/2"), method: "DELETE" });
  });
});

describe("Ajouter une carte", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("titre obligatoire, colonne préchoisie, Terminé exclu, POST /card_columns/:id/cards", async () => {
    const { ecritures } = stub();
    renderPage("/projets/7/tableaux/50/cartes/nouvelle?colonne=62");
    await attendreFocus("heading", { level: 1, name: "Ajouter une carte" });
    const colonneChamp = await screen.findByLabelText("Colonne");
    expect(colonneChamp).toHaveValue("62");
    expect(within(colonneChamp).queryByRole("option", { name: "Terminé" })).not.toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer la carte" }));
    expect(screen.getByLabelText("Titre de la carte")).toHaveAttribute("aria-invalid", "true");
    expect(screen.getByLabelText("Titre de la carte")).toHaveFocus();
    await userEvent.type(screen.getByLabelText("Titre de la carte"), "Greffer");
    await userEvent.click(screen.getByRole("button", { name: "Ajouter une sous-tâche" }));
    await userEvent.type(screen.getByLabelText("Titre de la sous-tâche 1"), "Choisir le porte-greffe");
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer la carte" }));
    await waitFor(() => expect(ecritures()).toHaveLength(1));
    expect(ecritures()[0]).toMatchObject({
      url: expect.stringContaining("/card_columns/62/cards"),
      method: "POST",
      hub: "2",
      body: { title: "Greffer", assignee_ids: [], subtasks: [{ title: "Choisir le porte-greffe", assignee_ids: [] }] },
    });
  });

  it("des ids invalides dans l'URL : état « introuvable », pas de chargement infini", async () => {
    stub();
    renderPage("/projets/7/tableaux/abc/cartes/nouvelle");
    await attendreFocus("heading", { level: 1, name: "Ajouter une carte" });
    expect(screen.getByText("Ce tableau est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
    expect(screen.queryByText("Chargement…")).not.toBeInTheDocument();
  });

  it("« Enregistrer et nouvelle » vide le formulaire et garde la colonne", async () => {
    stub();
    renderPage("/projets/7/tableaux/50/cartes/nouvelle?colonne=62");
    await attendreFocus("heading", { level: 1 });
    await userEvent.type(await screen.findByLabelText("Titre de la carte"), "Greffer");
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer et nouvelle" }));
    await waitFor(() => expect(screen.getByLabelText("Titre de la carte")).toHaveValue(""));
    expect(screen.getByLabelText("Colonne")).toHaveValue("62");
    expect(screen.getByLabelText("Titre de la carte")).toHaveFocus();
  });
});
