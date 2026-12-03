import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ReglagesCategories, ReglagesOutils, ReglagesPoles, ReglagesTypesReunion } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Les écrans « Le hub » des Réglages (C6) : Pôles, Outils, Catégories de
// messages, Types de réunion. Personnes fictives, hub fictif.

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
        { cle: "poles", libelle: "Pôles", url: "/app/hub/reglages/poles" },
        { cle: "outils", libelle: "Outils", url: "/app/hub/reglages/outils" },
        { cle: "categories_messages", libelle: "Catégories de messages", url: "/app/hub/reglages/categories-messages" },
        { cle: "types_reunion", libelle: "Types de réunion", url: "/app/hub/reglages/types-reunion" },
      ],
    },
  ],
};

const POLES: ReglagesPoles = {
  ...CADRE,
  poles: [
    { id: 1, cle: "design", libelle: "Design", actif: true, regles: [{ id: 9, taux: 30, taux_pole: 70, a_partir_du: "2026-01-01", retirable: true }] },
    { id: 2, cle: "academy", libelle: "Academy", actif: false, regles: [] },
  ],
};

const OUTILS: ReglagesOutils = {
  ...CADRE,
  outils: [
    { cle: "message_board", nom: "Annonces", nom_defaut: "Messages", nom_personnalise: "Annonces", basculable: true, actif: true, projets: 3, consequence: null },
    { cle: "campfire", nom: "Salon", nom_defaut: "Salon", nom_personnalise: null, basculable: true, actif: false, projets: 0, consequence: "Déborde du projet : les salons quittent les projets." },
    { cle: "palette", nom: "Palette", nom_defaut: "Palette", nom_personnalise: null, basculable: false, actif: true, projets: null, consequence: null },
  ],
};

const ORIGINE = [
  { emoji: "📣", name: "Annonce" },
  { emoji: "💡", name: "Idée" },
  { emoji: "❓", name: "Question" },
  { emoji: "📌", name: "Info" },
  { emoji: "🎉", name: "Bonne nouvelle" },
];
const CATEGORIES: ReglagesCategories = { ...CADRE, categories: ORIGINE, personnalisees: false, origine: ORIGINE };

const TYPES: ReglagesTypesReunion = {
  ...CADRE,
  types: [
    {
      id: 4, nom: "Semisto Day", description: "La réunion mensuelle", appel_sujets: true, rappel_organisateurs: false, reunions: 2, page: "/meeting_types/4",
      liens: [
        { id: 11, libelle: "Dossier", url: "/projects", interne: true },
        { id: 12, libelle: "Visio", url: "https://visio.exemple.org/semisto", interne: false },
      ],
    },
    { id: 5, nom: "Pépinière", description: "", appel_sujets: false, rappel_organisateurs: false, reunions: 0, page: "/meeting_types/5", liens: [] },
  ],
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
      if (url === `/api/v1/my/hub/reglages/${ecran}`) return ok({ [cle]: etat });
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

describe("Réglages du hub : Pôles", () => {
  it("un membre non admin voit l'accès réservé", async () => {
    stub("poles", "hub_reglages_poles", structuredClone(POLES), { role: "member" });
    renderPage("/hub/reglages/poles");
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("les pôles, leur état et leurs règles ; renommer et basculer", async () => {
    const appels = stub("poles", "hub_reglages_poles", structuredClone(POLES), {
      reponses: { "PATCH /api/v1/hub_settings/poles/2": [{}, 200, (e) => (e.poles[1]!.actif = true)] },
    });
    renderPage("/hub/reglages/poles");
    await screen.findByRole("heading", { level: 3, name: "Design" });
    expect(carte("Design")).toHaveTextContent("30 % au pot commun, 70 % au pot Design, à partir du 1 janvier 2026");
    expect(carte("Academy")).toHaveTextContent("Pas de règle : ce pôle ne verse rien au pot commun.");
    fireEvent.click(within(carte("Academy")).getByRole("button", { name: "Activer le pôle Academy" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Pôle « Academy » activé."));
    expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ enabled: true });
  });

  it("une règle : le taux se vérifie avant l'envoi, le champ fautif prend le focus à chaque refus", async () => {
    const appels = stub("poles", "hub_reglages_poles", structuredClone(POLES), {
      reponses: { "POST /api/v1/hub_settings/poles/2/contribution_rules": [{}, 201, (e) => e.poles[1]!.regles.push({ id: 10, taux: 25, taux_pole: 75, a_partir_du: "2026-07-01", retirable: true })] },
    });
    renderPage("/hub/reglages/poles");
    await screen.findByRole("heading", { level: 3, name: "Academy" });
    const form = screen.getByRole("form", { name: "Nouvelle règle pour Academy" });
    const taux = within(form).getByLabelText("Part au pot commun (%)");
    const poser = within(form).getByRole("button", { name: "Poser la règle" });
    fireEvent.change(taux, { target: { value: "140" } });
    fireEvent.click(poser);
    await waitFor(() => expect(taux).toHaveFocus());
    expect(taux).toHaveAttribute("aria-invalid", "true");
    expect(taux).toHaveAccessibleDescription("Part au pot commun : un nombre entier de 0 à 100.");
    const premiere = within(form).getByRole("alert");
    poser.focus();
    fireEvent.click(poser);
    await waitFor(() => expect(taux).toHaveFocus());
    expect(within(form).getByRole("alert")).not.toBe(premiere);

    fireEvent.change(taux, { target: { value: "25" } });
    fireEvent.change(within(form).getByLabelText("À partir du"), { target: { value: "2026-07-01" } });
    fireEvent.click(poser);
    await waitFor(() => expect(annonce()).toHaveTextContent("Règle posée pour Academy : 25 % au pot commun à partir du 1 juillet 2026."));
    expect(appels.find((a) => a.method === "POST")?.body).toEqual({ rate_percent: 25, effective_from: "2026-07-01" });
  });

  it("retirer une règle refusée : l'alerte dit pourquoi et prend le focus", async () => {
    stub("poles", "hub_reglages_poles", structuredClone(POLES), {
      reponses: { "DELETE /api/v1/hub_settings/poles/1/contribution_rules/9": [{ error: { code: "rule_in_use" } }, 422] },
    });
    renderPage("/hub/reglages/poles");
    await screen.findByRole("heading", { level: 3, name: "Design" });
    fireEvent.click(within(carte("Design")).getByRole("button", { name: /^Retirer la règle : 30 %/ }));
    fireEvent.click(within(carte("Design")).getByRole("button", { name: "Retirer la règle" }));
    const alerte = await within(carte("Design")).findByRole("alert");
    expect(alerte).toHaveTextContent("Cette règle a servi à clôturer un bilan");
    await waitFor(() => expect(alerte).toHaveFocus());
  });
});

describe("Réglages du hub : Pôles, autres refus", () => {
  it("un retrait refusé pour une autre raison dit celle du serveur", async () => {
    stub("poles", "hub_reglages_poles", structuredClone(POLES), {
      reponses: { "DELETE /api/v1/hub_settings/poles/1/contribution_rules/9": [{ error: { code: "invalid", messages: ["Le serveur a refusé."] } }, 422] },
    });
    renderPage("/hub/reglages/poles");
    await screen.findByRole("heading", { level: 3, name: "Design" });
    expect(carte("Design")).toHaveTextContent("Clé : design");
    fireEvent.click(within(carte("Design")).getByRole("button", { name: /^Retirer la règle : 30 %/ }));
    fireEvent.click(within(carte("Design")).getByRole("button", { name: "Retirer la règle" }));
    const alerte = await within(carte("Design")).findByRole("alert");
    expect(alerte).toHaveTextContent("Règle pas retirée : Le serveur a refusé.");
  });
});

describe("Réglages du hub : Outils", () => {
  it("le nom, le nom d'origine, l'usage, la conséquence et l'outil sans bascule", async () => {
    stub("outils", "hub_reglages_outils", structuredClone(OUTILS));
    renderPage("/hub/reglages/outils");
    await screen.findByRole("heading", { level: 3, name: "Annonces" });
    expect(carte("Annonces")).toHaveTextContent("Par défaut : Messages");
    expect(carte("Annonces")).toHaveTextContent("3 projets l'utilisent");
    expect(within(carte("Annonces")).getByLabelText("Nom pour les prochains projets")).toHaveValue("Annonces");
    expect(carte("Salon")).toHaveTextContent("Déborde du projet : les salons quittent les projets.");
    expect(carte("Palette")).toHaveTextContent("Pas de bascule");
    expect(within(carte("Palette")).queryByRole("button", { name: /Désactiver|Réactiver/ })).toBeNull();
  });

  it("désactiver se confirme, puis le focus revient au bouton ; renommer l'annonce", async () => {
    const appels = stub("outils", "hub_reglages_outils", structuredClone(OUTILS), {
      reponses: {
        "PATCH /api/v1/hub_settings/tools/message_board/toggle": [{}, 200, (e) => (e.outils[0]!.actif = false)],
        "PATCH /api/v1/hub_settings/tools/message_board": [{}, 200, (e) => ((e.outils[0]!.nom = "Messages"), (e.outils[0]!.nom_personnalise = null))],
      },
    });
    renderPage("/hub/reglages/outils");
    await screen.findByRole("heading", { level: 3, name: "Annonces" });
    fireEvent.click(within(carte("Annonces")).getByRole("button", { name: "Désactiver Annonces" }));
    await waitFor(() => expect(within(carte("Annonces")).getByText(/Désactiver « Annonces » dans tout le hub \?/)).toHaveFocus());
    fireEvent.click(within(carte("Annonces")).getByRole("button", { name: "Désactiver l'outil" }));
    await waitFor(() => expect(within(carte("Annonces")).getByRole("button", { name: "Réactiver Annonces" })).toHaveFocus());
    expect(annonce()).toHaveTextContent("« Annonces » est désactivé dans ce hub.");
    expect(appels.find((a) => a.url.endsWith("/toggle"))?.body).toEqual({ enabled: false });

    const nom = within(carte("Annonces")).getByLabelText("Nom pour les prochains projets");
    fireEvent.change(nom, { target: { value: "" } });
    fireEvent.click(within(carte("Annonces")).getByRole("button", { name: "Enregistrer le nom de Annonces" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("L'outil reprend son nom d'origine, « Messages »."));
    expect(appels.find((a) => a.url.endsWith("/tools/message_board"))?.body).toEqual({ name: "" });
  });
});

describe("Réglages du hub : Catégories de messages", () => {
  it("modifier la liste, retirer une ligne, en ajouter une, puis enregistrer d'un bloc", async () => {
    const appels = stub("categories-messages", "hub_reglages_categories", structuredClone(CATEGORIES), {
      reponses: { "PUT /api/v1/hub_settings/message_categories": [{}, 200, (e) => ((e.personnalisees = true), (e.categories = [{ emoji: "📣", name: "Annonce" }, { emoji: null, name: "Chantier" }]))] },
    });
    renderPage("/hub/reglages/categories-messages");
    await screen.findByLabelText("Nom de la catégorie 5");
    expect(screen.getByText("Ce hub utilise les catégories d'origine.")).toBeInTheDocument();
    for (let i = 0; i < 4; i++) fireEvent.click(screen.getAllByRole("button", { name: /^Retirer la catégorie (Idée|Question|Info|Bonne nouvelle)$/ })[0]!);
    expect(screen.getByLabelText("Nom de la catégorie 1")).toHaveValue("Annonce");
    fireEvent.click(screen.getByRole("button", { name: "+ Une autre catégorie" }));
    const nouvelle = screen.getByLabelText("Nom de la catégorie 2");
    await waitFor(() => expect(nouvelle).toHaveFocus());
    fireEvent.change(nouvelle, { target: { value: " Chantier " } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer les catégories" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Catégories enregistrées. Elles vaudront pour les prochains projets."));
    expect(appels.find((a) => a.method === "PUT")?.body).toEqual({ categories: [{ emoji: "📣", name: "Annonce" }, { emoji: null, name: "Chantier" }] });
    expect(await screen.findByRole("heading", { name: "Catégories d'origine" })).toBeInTheDocument();
  });

  it("une liste vide est refusée avant l'envoi, à chaque fois ; revenir à l'origine se confirme", async () => {
    const etat: ReglagesCategories = { ...structuredClone(CATEGORIES), personnalisees: true, categories: [{ emoji: null, name: "Chantier" }] };
    const appels = stub("categories-messages", "hub_reglages_categories", etat, {
      reponses: { "DELETE /api/v1/hub_settings/message_categories": [{}, 200, (e) => ((e.personnalisees = false), (e.categories = ORIGINE))] },
    });
    renderPage("/hub/reglages/categories-messages");
    fireEvent.change(await screen.findByLabelText("Nom de la catégorie 1"), { target: { value: "" } });
    const enregistrer = screen.getByRole("button", { name: "Enregistrer les catégories" });
    fireEvent.click(enregistrer);
    const premiere = await screen.findByRole("alert");
    expect(premiere).toHaveTextContent("Garde au moins une catégorie.");
    await waitFor(() => expect(premiere).toHaveFocus());
    enregistrer.focus();
    fireEvent.click(enregistrer);
    await waitFor(() => expect(screen.getByRole("alert")).toHaveFocus());
    expect(screen.getByRole("alert")).not.toBe(premiere);
    expect(appels.some((a) => a.method === "PUT")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Revenir aux catégories d'origine" }));
    await waitFor(() => expect(screen.getByText(/Revenir aux cinq catégories d'origine \?/)).toHaveFocus());
    fireEvent.click(screen.getByRole("button", { name: "Revenir à l'origine" }));
    await waitFor(() => expect(screen.getByRole("heading", { name: "Catégories des prochains projets" })).toHaveFocus());
    expect(annonce()).toHaveTextContent("Retour aux catégories d'origine.");
    expect(screen.getByLabelText("Nom de la catégorie 5")).toHaveValue("Bonne nouvelle");
  });
});

describe("Réglages du hub : Types de réunion", () => {
  it("les types, leurs réunions, leurs liens dans l'ordre, interne ou externe", async () => {
    stub("types-reunion", "hub_reglages_types_reunion", structuredClone(TYPES));
    renderPage("/hub/reglages/types-reunion");
    await screen.findByRole("heading", { level: 3, name: "Semisto Day" });
    const day = carte("Semisto Day");
    expect(day).toHaveTextContent("2 réunions");
    expect(day).toHaveTextContent("Appel à sujets");
    expect(within(day).getByRole("link", { name: "Voir la page du type" })).toHaveAttribute("href", "/meeting_types/4");
    const liens = within(day).getAllByRole("link", { name: /Dossier|Visio/ });
    expect(liens.map((l) => l.textContent)).toEqual(["Dossier", "Visio (s'ouvre dans un nouvel onglet)"]);
    expect(liens[1]).toHaveAttribute("target", "_blank");
    expect(within(day).getByRole("button", { name: "Monter « Dossier »" })).toHaveAttribute("aria-disabled", "true");
    expect(carte("Pépinière")).toHaveTextContent("Aucun lien pour l'instant");
  });

  it("descendre un lien : l'ordre relu, et le focus passe à l'autre flèche au bout", async () => {
    const appels = stub("types-reunion", "hub_reglages_types_reunion", structuredClone(TYPES), {
      reponses: { "PATCH /api/v1/meeting_types/4/links/11/move": [{}, 200, (e) => e.types[0]!.liens.reverse()] },
    });
    renderPage("/hub/reglages/types-reunion");
    await screen.findByRole("heading", { level: 3, name: "Semisto Day" });
    fireEvent.click(within(carte("Semisto Day")).getByRole("button", { name: "Descendre « Dossier »" }));
    await waitFor(() => expect(within(carte("Semisto Day")).getByRole("button", { name: "Monter « Dossier »" })).toHaveFocus());
    expect(appels.find((a) => a.url.endsWith("/move"))?.body).toEqual({ direction: "down" });
    expect(annonce()).toHaveTextContent("« Dossier » est maintenant le 2e sur 2.");
  });

  it("enregistrer un type puis un lien : le focus revient sur leur bouton « Modifier », relu après le rendu", async () => {
    // Le navigateur peut servir une frame avant le rendu qui rend le bouton : on joue ce cas,
    // un requestAnimationFrame immédiat. Seul un effet post-commit retrouve alors la cible.
    vi.stubGlobal("requestAnimationFrame", (f: FrameRequestCallback) => (f(0), 0));
    stub("types-reunion", "hub_reglages_types_reunion", structuredClone(TYPES), {
      reponses: {
        "PATCH /api/v1/meeting_types/4": [{}, 200, (e) => void (e.types[0]!.nom = "Journée Semisto")],
        "PATCH /api/v1/meeting_types/4/links/11": [{}, 200, (e) => void (e.types[0]!.liens[0]!.libelle = "Classeur")],
      },
    });
    renderPage("/hub/reglages/types-reunion");
    await screen.findByRole("heading", { level: 3, name: "Semisto Day" });
    fireEvent.click(within(carte("Semisto Day")).getByRole("button", { name: "Modifier le type Semisto Day" }));
    const nom = await waitFor(() => {
      const n = document.getElementById("type-4-nom") as HTMLInputElement;
      expect(n).toHaveFocus();
      return n;
    });
    fireEvent.change(nom, { target: { value: "Journée Semisto" } });
    fireEvent.click(within(carte("Semisto Day")).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier le type Journée Semisto" })).toHaveFocus());
    expect(document.activeElement).not.toBe(document.body);
    expect(annonce()).toHaveTextContent("Type « Journée Semisto » mis à jour.");

    const day = carte("Journée Semisto");
    fireEvent.click(within(day).getByRole("button", { name: "Modifier le lien Dossier" }));
    const form = within(day).getByRole("form", { name: "Modifier le lien Dossier" });
    fireEvent.change(within(form).getByLabelText("Libellé"), { target: { value: "Classeur" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByRole("button", { name: "Modifier le lien Classeur" })).toHaveFocus());
    expect(annonce()).toHaveTextContent("Lien « Classeur » mis à jour.");
  });

  it("un lien à l'adresse invalide est refusé sur son champ, avant l'envoi", async () => {
    const appels = stub("types-reunion", "hub_reglages_types_reunion", structuredClone(TYPES));
    renderPage("/hub/reglages/types-reunion");
    await screen.findByRole("heading", { level: 3, name: "Pépinière" });
    const form = screen.getByRole("form", { name: "Ajouter un lien à Pépinière" });
    fireEvent.change(within(form).getByLabelText("Libellé"), { target: { value: "Carnet" } });
    const adresse = within(form).getByLabelText("Adresse");
    fireEvent.change(adresse, { target: { value: "javascript:alert(1)" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter le lien" }));
    await waitFor(() => expect(adresse).toHaveFocus());
    expect(adresse).toHaveAttribute("aria-invalid", "true");
    expect(within(form).getByRole("alert")).toHaveTextContent("Adresse : une adresse complète");
    expect(appels.some((a) => a.method === "POST")).toBe(false);
  });

  it("ajouter un type avec ses deux cases, puis le supprimer : le focus suit", async () => {
    const appels = stub("types-reunion", "hub_reglages_types_reunion", structuredClone(TYPES), {
      reponses: {
        "POST /api/v1/meeting_types": [
          { meeting_type: { id: 6 } },
          201,
          (e) => e.types.push({ id: 6, nom: "Conseil", description: "", appel_sujets: false, rappel_organisateurs: true, reunions: 0, page: "/meeting_types/6", liens: [] }),
        ],
        "DELETE /api/v1/meeting_types/4": [{}, 204, (e) => e.types.splice(0, 1)],
      },
    });
    renderPage("/hub/reglages/types-reunion");
    await screen.findByRole("heading", { level: 3, name: "Semisto Day" });
    const ajout = screen.getByRole("region", { name: "Ajouter un type de réunion" });
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter le type" }));
    const nom = within(ajout).getByLabelText("Nom");
    await waitFor(() => expect(nom).toHaveFocus());
    expect(nom).toHaveAccessibleDescription("Nom : à remplir.");
    fireEvent.change(nom, { target: { value: "Conseil" } });
    fireEvent.click(within(ajout).getByRole("checkbox", { name: "Rappeler leur engagement aux organisateurs 5 jours avant" }));
    fireEvent.click(within(ajout).getByRole("button", { name: "Ajouter le type" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Conseil" })).toHaveFocus());
    expect(appels.find((a) => a.method === "POST")?.body).toEqual({
      meeting_type: { name: "Conseil", description: "", topics_call_enabled: false, organizer_reminder_enabled: true },
    });

    fireEvent.click(within(carte("Semisto Day")).getByRole("button", { name: "Supprimer le type Semisto Day" }));
    expect(within(carte("Semisto Day")).getByText(/Les 2 réunions qui le portent sont gardées/)).toBeInTheDocument();
    fireEvent.click(within(carte("Semisto Day")).getByRole("button", { name: "Supprimer le type" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 3, name: "Pépinière" })).toHaveFocus());
    expect(annonce()).toHaveTextContent("Type « Semisto Day » supprimé.");
  });
});
