import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Essentiel as Base, EssentielDuHub, EssentielDUnProjet } from "../api/essentiel";
import { repondreSommaireVide } from "../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const POLE = { key: "heroes", label: "Food Forest Heroes", color: "#2f7d4f" };
const ERPENT = { id: 7, name: "Forêt comestible d'Erpent", pole: POLE };
const HAIE = { id: 8, name: "Haie vive", pole: null };
const JULIE = { id: 2, name: "Julie Dupont" };
const TOM = { id: 3, name: "Tom Lambert" };

const tache = (n: number) => ({
  recording_id: 100 + n, titre: `Tâche ${n}`, terminee_le: "2026-12-03", par: JULIE, lien: { v1: `/ouvrir/recording/${100 + n}` },
});

const BASE: Base = {
  periode: 7, periodes: [7, 14, 30], du: "2026-12-03", au: "2026-12-09", vide: false,
  compteurs: { messages: 1, evenements: 1, taches: 8, heures: 5.5, heures_label: "5,5 h", personnes_heures: 2 },
  taches_par_projet_max: 6,
  messages: [
    {
      recording_id: 10, titre: "Plantation samedi", auteur: JULIE, date: "2026-12-05", extrait: "On plante les fruitiers à 9 h.",
      commentaires: 2, projet: ERPENT, lien: { app: "/projets/7/messages/10" },
    },
  ],
  evenements: [
    {
      recording_id: 20, titre: "Réunion d'équipe", date: "2026-12-04", toute_la_journee: false, debut: "09:00", fin: "10:00", lieu: "Salle des fêtes",
      projet: HAIE, personnes: [JULIE, TOM], presents: true, lien: { app: "/events/20" },
    },
  ],
  taches: [
    { projet: ERPENT, taches: [1, 2, 3, 4, 5, 6, 7, 8].map(tache) },
  ],
  heures: [
    { personne: JULIE, heures: 3.5, heures_label: "3,5 h", projets: [{ id: 7, name: "Forêt comestible d'Erpent", heures: 3.5, heures_label: "3,5 h" }] },
    { personne: TOM, heures: 2, heures_label: "2 h", projets: [{ id: 8, name: "Haie vive", heures: 2, heures_label: "2 h" }] },
  ],
};

const HUB: EssentielDuHub = {
  ...BASE,
  filtres: { project_id: null, person_id: null },
  projets: [ERPENT, HAIE],
  personnes: [JULIE, TOM],
};

const PROJET: EssentielDUnProjet = {
  ...BASE,
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, kind: "Cercle", pole: POLE, archived: false },
  onglets: { messages: true, taches: true, documents: false },
};

function stub(reponse: (url: string) => unknown | number) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = reponse(url);
      if (typeof r === "number") return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: r }));
      return Promise.resolve(new Response(JSON.stringify(structuredClone(r)), { status: 200 }));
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

const hub = (d: EssentielDuHub = HUB) => ({ hub_essentiel: d });
const projet = (d: EssentielDUnProjet = PROJET) => ({ project_essentiel: d });

describe("L'essentiel du hub", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("rend les chiffres et les quatre sections, avec les pastilles de projet et les liens", async () => {
    const appels = stub(() => hub());
    renderPage("/activity");
    expect(await screen.findByRole("heading", { level: 1, name: "Activité" })).toBeTruthy();
    expect(await screen.findByRole("heading", { level: 2, name: /Messages publiés/ })).toBeTruthy();
    expect(appels).toContain("/api/v1/my/hub/essentiel");

    const chiffres = screen.getByRole("list", { name: "La période en chiffres" });
    expect(within(chiffres).getByRole("link", { name: /1 message publié/ }).getAttribute("href")).toBe("#essentiel-messages");
    expect(within(chiffres).getByRole("link", { name: /8 tâches terminées/ })).toBeTruthy();
    expect(within(chiffres).getByText("5,5 h")).toBeTruthy();

    const messages = screen.getByTestId("essentiel-messages");
    const lien = within(messages).getByRole("link", { name: /Plantation samedi/ });
    expect(lien.getAttribute("href")).toBe("/projets/7/messages/10");
    expect(lien.textContent).toContain("Par Julie Dupont");
    expect(lien.textContent).toContain("Forêt comestible d'Erpent");
    expect(lien.textContent).toContain("2 commentaires");

    const evenements = screen.getByTestId("essentiel-evenements");
    const evt = within(evenements).getByRole("link", { name: /Réunion d'équipe/ });
    expect(evt.getAttribute("href")).toBe("/events/20");
    expect(evt.textContent).toContain("09:00 à 10:00");
    expect(evt.textContent).toContain("Salle des fêtes");
    expect(evt.textContent).toContain("2 présents");

    expect(within(screen.getByTestId("essentiel-heures")).getAllByTestId("essentiel-heures-personne")).toHaveLength(2);
    expect(screen.getByTestId("essentiel-heures-total").textContent).toContain("5,5 h");
    // Lecture seule : aucun bouton d'écriture.
    expect(within(screen.getByRole("main")).queryAllByRole("button")).toHaveLength(0);
  });

  it("les tâches d'un projet se replient au-delà de six, derrière « Voir les N autres »", async () => {
    stub(() => hub());
    renderPage("/activity");
    const groupe = await screen.findByTestId("essentiel-taches-projet");
    const visibles = within(groupe).getAllByRole("link").filter((l) => /^Tâche/.test(l.textContent ?? "") || /Tâche \d/.test(l.textContent ?? ""));
    expect(visibles.length).toBe(8); // les deux dernières sont dans <details>, rendues mais repliées
    const resume = within(groupe).getByText("Voir les 2 autres");
    expect(resume.closest("details")?.hasAttribute("open")).toBe(false);
    expect(within(groupe).getByRole("link", { name: /Forêt comestible d'Erpent/ }).getAttribute("href")).toBe("/projets/7");
  });

  it("« Voir les N autres » reste visible et garde le focus une fois ouvert, et dit « Masquer »", async () => {
    stub(() => hub());
    renderPage("/activity");
    const groupe = await screen.findByTestId("essentiel-taches-projet");
    const resume = within(groupe).getByText("Voir les 2 autres").closest("summary") as HTMLElement;
    expect(resume.className).not.toContain("group-open:hidden");
    resume.focus();
    fireEvent.click(resume);
    await waitFor(() => expect(resume.closest("details")?.hasAttribute("open")).toBe(true));
    expect(document.activeElement).not.toBe(document.body);
    expect(document.activeElement).toBe(resume);
    expect(within(resume).getByText("Masquer")).toBeTruthy();
  });

  it("la période et les filtres passent dans l'URL et la requête", async () => {
    const appels = stub(() => hub());
    const router = renderPage("/activity");
    await screen.findByRole("heading", { level: 2, name: /Messages publiés/ });
    const periodes = screen.getByRole("navigation", { name: "Période" });
    expect(within(periodes).getByRole("link", { name: "7 jours" }).getAttribute("aria-current")).toBe("true");

    fireEvent.click(within(periodes).getByRole("link", { name: "30 jours" }));
    await waitFor(() => expect(router.state.location.search).toBe("?period=30"));
    await waitFor(() => expect(appels.some((u) => u.includes("period=30"))).toBe(true));

    fireEvent.change(screen.getByRole("combobox", { name: "Projet" }), { target: { value: "haie" } });
    fireEvent.click(await screen.findByRole("option", { name: "Haie vive" }));
    await waitFor(() => expect(appels.some((u) => u.includes("period=30") && u.includes("project_id=8"))).toBe(true));
    fireEvent.change(screen.getByRole("combobox", { name: "Personne" }), { target: { value: "tom" } });
    fireEvent.click(await screen.findByRole("option", { name: "Tom Lambert" }));
    await waitFor(() => expect(appels.some((u) => u.includes("person_id=3"))).toBe(true));
    // « Voir tout le fil » garde les filtres, la période de l'essentiel n'a pas de sens dans le fil.
    expect(screen.getByRole("link", { name: "Voir tout le fil" }).getAttribute("href")).toBe("/activity/fil?project_id=8&person_id=3");

    fireEvent.click(screen.getByRole("button", { name: "Retirer les filtres" }));
    await waitFor(() => expect(router.state.location.search).toBe("?period=30"));
  });

  it("un lien avec période et filtres rouvre l'essentiel filtré", async () => {
    const appels = stub(() => hub());
    renderPage("/activity?period=14&project_id=7&person_id=2");
    await screen.findByRole("heading", { level: 2, name: /Messages publiés/ });
    expect(appels.some((u) => u.includes("period=14") && u.includes("project_id=7") && u.includes("person_id=2"))).toBe(true);
    expect(screen.getByRole("button", { name: "Retirer les filtres" })).toBeTruthy();
  });

  it("une section sans contenu disparaît, sa tuile s'éteint ; période vide : l'état honnête de la v1", async () => {
    stub(() => hub({ ...HUB, messages: [], compteurs: { ...HUB.compteurs, messages: 0 } }));
    renderPage("/activity");
    await screen.findByRole("heading", { level: 2, name: /Événements qui ont eu lieu/ });
    expect(screen.queryByRole("heading", { level: 2, name: /Messages publiés/ })).toBeNull();
    expect(within(screen.getByRole("list", { name: "La période en chiffres" })).queryByRole("link", { name: /message/ })).toBeNull();
    cleanup();

    stub(() => hub({ ...HUB, vide: true, messages: [], evenements: [], taches: [], heures: [] }));
    renderPage("/activity");
    expect(await screen.findByRole("heading", { level: 2, name: "Rien de marquant sur cette période" })).toBeTruthy();
    expect(screen.getByRole("link", { name: "Voir tout le fil" })).toBeTruthy();
  });

  it("un échec au premier chargement se dit, avec « Réessayer »", async () => {
    let n = 0;
    stub(() => (n++ < 3 ? 500 : hub()));
    renderPage("/activity");
    const alerte = await screen.findByRole("alert", {}, { timeout: 5000 });
    expect(alerte.textContent).toContain("Impossible de charger l'essentiel");
    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    expect(await screen.findByRole("heading", { level: 2, name: /Messages publiés/ })).toBeTruthy();
  }, 15000);
});

describe("L'essentiel d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en-tête, onglets avec Activité courante, sans pastille de projet, fil complet derrière un lien", async () => {
    const appels = stub(() => projet());
    renderPage("/projets/7/activite");
    expect(await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" })).toBeTruthy();
    await screen.findByRole("heading", { level: 2, name: /Messages publiés/ });
    expect(appels).toContain("/api/v1/my/projects/7/essentiel");
    const nav = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(nav).getByRole("link", { name: "Activité" }).getAttribute("aria-current")).toBe("page");
    const message = within(screen.getByTestId("essentiel-messages")).getByRole("link", { name: /Plantation samedi/ });
    expect(message.textContent).not.toContain("Forêt comestible d'Erpent");
    expect(screen.getByRole("link", { name: "Voir tout le fil" }).getAttribute("href")).toBe("/projets/7/activite/fil");
    expect(within(screen.getByTestId("essentiel-heures")).queryByText("Haie vive")).toBeNull();
  });

  it("la période se choisit par l'URL", async () => {
    const appels = stub(() => projet());
    const router = renderPage("/projets/7/activite");
    await screen.findByRole("heading", { level: 2, name: /Messages publiés/ });
    fireEvent.click(within(screen.getByRole("navigation", { name: "Période" })).getByRole("link", { name: "14 jours" }));
    await waitFor(() => expect(router.state.location.search).toBe("?period=14"));
    await waitFor(() => expect(appels).toContain("/api/v1/my/projects/7/essentiel?period=14"));
  });

  it("le fil complet garde son adresse et ramène à l'essentiel", async () => {
    stub(() => ({ project_activity: { projet: PROJET.projet, onglets: PROJET.onglets, jours: [], suite: null } }));
    renderPage("/projets/7/activite/fil");
    const retour = await screen.findByRole("link", { name: /L'essentiel/ });
    expect(retour.getAttribute("href")).toBe("/projets/7/activite");
  });

  it("404 : introuvable, sans réessayer", async () => {
    stub(() => 404);
    renderPage("/projets/7/activite");
    expect(await screen.findByText(/introuvable, ou tu n'as pas accès à son activité/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
  });
});
