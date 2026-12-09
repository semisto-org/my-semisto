import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ActiviteDuProjet } from "../../api/projectActivity";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PROJET = { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, kind: "Cercle", pole: { key: "heroes", label: "Food Forest Heroes", color: "#2f7d4f" }, archived: false };

const PAGE_1: ActiviteDuProjet = {
  projet: PROJET,
  onglets: { messages: true, taches: true, documents: false },
  jours: [
    {
      date: "2026-12-02", suite: false, silence: 0, actifs: 2,
      personnes: [{ id: 2, name: "Julie Dupont" }, { id: 3, name: "Tom Lambert" }],
      pointage: { total: 5.5, total_label: "5,5 h", lignes: [{ id: 2, name: "Julie Dupont", first_name: "Julie", heures: 5.5, heures_label: "5,5 h" }] },
      lignes: [
        { genre: "geste", id: "e1", acteur: "Tom Lambert", texte: "a renommé le projet « Forêt comestible d'Erpent »" },
        { genre: "objet", id: "o10", recording_id: 10, titre: "Plantation samedi", type: "Message", resume: "1 ajout et 2 commentaires", acteurs: "Julie Dupont et Tom Lambert", lien: { app: "/projets/7/messages/10" } },
        { genre: "objet", id: "o11", recording_id: 11, titre: "Préparer le terrain", type: "Tâche", resume: "1 tâche terminée", acteurs: "Julie Dupont", lien: { v1: "/ouvrir/recording/11" } },
      ],
    },
    {
      date: "2026-11-28", suite: false, silence: 3, actifs: 1, personnes: [{ id: 2, name: "Julie Dupont" }], pointage: null,
      lignes: [{ genre: "repli", id: "r20", recording_id: 20, texte: "Le plan a été mis à jour", acteurs: "Julie Dupont", lien: { v1: "/ouvrir/recording/20" } }],
    },
  ],
  suite: { cursor_at: "2026-11-28T09:00:00.000000+01:00", cursor_id: 99, after_day: "2026-11-28" },
};

const PAGE_2: ActiviteDuProjet = {
  projet: PROJET,
  onglets: PAGE_1.onglets,
  jours: [
    { date: "2026-11-28", suite: true, silence: 0, actifs: 1, personnes: [], pointage: null,
      lignes: [{ genre: "objet", id: "o30", recording_id: 30, titre: "Plan de plantation", type: "Document", resume: "1 mise à jour", acteurs: "Tom Lambert", lien: { v1: "/ouvrir/recording/30" } }] },
    { date: "2026-11-20", suite: false, silence: 7, actifs: 1, personnes: [{ id: 3, name: "Tom Lambert" }], pointage: null,
      lignes: [{ genre: "objet", id: "o31", recording_id: 31, titre: "Achats", type: "Liste de tâches", resume: "1 ajout", acteurs: "Tom Lambert", lien: { v1: "/ouvrir/recording/31" } }] },
  ],
  suite: null,
};

function stub(reponses: Record<string, ActiviteDuProjet | number>, echecs = 0) {
  const appels: string[] = [];
  let restants = echecs;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (restants > 0) {
        restants -= 1;
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: 500 }));
      }
      const cle = url.includes("cursor_id") ? "suite" : "premiere";
      const r = reponses[cle];
      if (typeof r === "number" || r === undefined) {
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: typeof r === "number" ? r : 500 }));
      }
      return Promise.resolve(new Response(JSON.stringify({ project_activity: structuredClone(r) }), { status: 200 }));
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

const fil = () => screen.getByRole("region", { name: "Activité du projet" });
const jourDe = (nom: RegExp) => screen.getByRole("heading", { level: 2, name: nom }).closest("[data-testid='jour']") as HTMLElement;
const trouverJour = async (nom: RegExp) => (await screen.findByRole("heading", { level: 2, name: nom })).closest("[data-testid='jour']") as HTMLElement;

describe("Activité d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en-tête, onglets avec Activité courante, lien vers la v1", async () => {
    const appels = stub({ premiere: PAGE_1 });
    renderPage("/projets/7/activite/fil");
    expect(await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" })).toBeTruthy();
    expect(appels).toContain("/api/v1/my/projects/7/activity");
    const nav = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(nav).getByRole("link", { name: "Activité" }).getAttribute("aria-current")).toBe("page");
    expect(within(nav).getByRole("link", { name: "Accueil du projet" }).getAttribute("href")).toBe("/projets/7");
    expect(within(nav).getByRole("link", { name: "Messages" }).getAttribute("href")).toBe("/projets/7/messages");
    expect(within(nav).queryByRole("link", { name: "Documents" })).toBeNull();
    expect(within(nav).getAllByRole("link").map((l) => l.textContent)).toEqual(["Accueil du projet", "Activité", "Messages", "Tâches"]);
    expect(screen.getByRole("link", { name: "Ouvrir dans l'ancienne version" }).getAttribute("href")).toBe("/ouvrir/projet/7");
    // Lecture seule : aucun bouton d'écriture, seulement « Voir plus ».
    expect(within(screen.getByRole("main")).getAllByRole("button").map((b) => b.textContent)).toEqual(["Voir plus"]);
  });

  it("les journées, le silence, les personnes actives, le pointage et qui a fait quoi", async () => {
    stub({ premiere: PAGE_1 });
    renderPage("/projets/7/activite/fil");
    const jour = await trouverJour(/2 décembre 2026/);
    expect(within(jour).getByText("2 personnes actives")).toBeTruthy();
    expect(within(jour).getByText("Pointage")).toBeTruthy();
    expect(within(jour).getAllByText("5,5 h").length).toBe(2);
    expect(within(jour).getByText("Tom Lambert")).toBeTruthy();
    expect(within(jour).getByText(/a renommé le projet/)).toBeTruthy();
    const message = within(jour).getByRole("link", { name: /Plantation samedi/ });
    expect(message.getAttribute("href")).toBe("/projets/7/messages/10");
    expect(message.textContent).toContain("1 ajout et 2 commentaires, par Julie Dupont et Tom Lambert");
    expect(within(jour).getByRole("link", { name: /Préparer le terrain/ }).getAttribute("href")).toBe("/ouvrir/recording/11");
    const avant = jourDe(/28 novembre 2026/);
    expect(within(avant).getByText("Aucune activité pendant 3 jours")).toBeTruthy();
    expect(within(avant).getByRole("link", { name: /Le plan a été mis à jour/ }).getAttribute("href")).toBe("/ouvrir/recording/20");
  });

  it("« Voir plus » ramène la tranche suivante par curseur et recolle la journée coupée", async () => {
    const appels = stub({ premiere: PAGE_1, suite: PAGE_2 });
    renderPage("/projets/7/activite/fil");
    fireEvent.click(await screen.findByRole("button", { name: "Voir plus" }));
    const nouvelle = await trouverJour(/20 novembre 2026/);
    const appel = appels.find((u) => u.includes("cursor_id"));
    expect(appel).toBe(
      "/api/v1/my/projects/7/activity?cursor_at=2026-11-28T09%3A00%3A00.000000%2B01%3A00&cursor_id=99&after_day=2026-11-28",
    );
    // Le 28 novembre ne s'annonce qu'une fois, et porte ses lignes des deux tranches.
    expect(screen.getAllByRole("heading", { level: 2, name: /28 novembre 2026/ }).length).toBe(1);
    const coupee = jourDe(/28 novembre 2026/);
    expect(within(coupee).getByRole("link", { name: /Plan de plantation/ })).toBeTruthy();
    expect(within(coupee).getByRole("link", { name: /Le plan a été mis à jour/ })).toBeTruthy();
    await waitFor(() => expect(document.activeElement?.textContent).toBe(within(nouvelle).getByRole("heading", { level: 2 }).textContent));
    expect(within(fil()).queryByRole("button", { name: "Voir plus" })).toBeNull();
  });

  it("un objet touché des deux côtés de la frontière n'apparaît qu'une fois", async () => {
    const suite = structuredClone(PAGE_2);
    suite.jours[0]!.lignes.push(structuredClone(PAGE_1.jours[1]!.lignes[0]!));
    stub({ premiere: PAGE_1, suite });
    renderPage("/projets/7/activite/fil");
    fireEvent.click(await screen.findByRole("button", { name: "Voir plus" }));
    await trouverJour(/20 novembre 2026/);
    const coupee = jourDe(/28 novembre 2026/);
    expect(within(coupee).getAllByRole("link", { name: /Le plan a été mis à jour/ }).length).toBe(1);
    expect(within(coupee).getAllByRole("listitem").length).toBe(2);
  });

  it("une tranche suivante refusée (404) garde le fil et le focus sur « Voir plus »", async () => {
    stub({ premiere: PAGE_1, suite: 404 });
    renderPage("/projets/7/activite/fil");
    const plus = await screen.findByRole("button", { name: "Voir plus" });
    plus.focus();
    fireEvent.click(plus);
    expect(await screen.findByRole("alert")).toBeTruthy();
    expect(screen.getByText("Impossible de charger la suite du fil.")).toBeTruthy();
    expect(screen.queryByText(/introuvable/)).toBeNull();
    expect(jourDe(/2 décembre 2026/)).toBeTruthy();
    expect(document.activeElement).toBe(screen.getByRole("button", { name: "Voir plus" }));
  });

  it("le type suit le titre après une espace dans le nom du lien", async () => {
    stub({ premiere: PAGE_1 });
    renderPage("/projets/7/activite/fil");
    expect(await screen.findByRole("link", { name: /^Plantation samedi · Message/ })).toBeTruthy();
  });

  it("fil vide : l'état honnête de la v1", async () => {
    stub({ premiere: { ...PAGE_1, jours: [], suite: null } });
    renderPage("/projets/7/activite/fil");
    expect(await screen.findByRole("heading", { name: "Rien n'a encore bougé ici" })).toBeTruthy();
  });

  it("404 : introuvable, sans réessayer", async () => {
    stub({ premiere: 404 });
    renderPage("/projets/7/activite/fil");
    expect(await screen.findByText(/introuvable, ou tu n'as pas accès à son activité/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });

  it("erreur serveur : Réessayer recharge et rend le focus au titre", async () => {
    stub({ premiere: PAGE_1 }, 3);
    renderPage("/projets/7/activite/fil");
    const reessayer = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    fireEvent.click(reessayer);
    const titre = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    await waitFor(() => expect(document.activeElement).toBe(titre));
  }, 10000);
});
