import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { ActiviteDuHub as Donnees } from "../api/hubActivity";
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
const CHOIX = {
  projets: [
    { id: 7, name: "Forêt comestible d'Erpent", pole: POLE },
    { id: 8, name: "Haie vive", pole: null },
  ],
  personnes: [
    { id: 2, name: "Julie Dupont" },
    { id: 3, name: "Tom Lambert" },
  ],
};
const SANS_FILTRE = { project_id: null, person_id: null, q: "" };

const PAGE_1: Donnees = {
  ...CHOIX,
  filtres: SANS_FILTRE,
  jours: [
    {
      date: "2026-12-02", suite: false, silence: 0, actifs: 2,
      personnes: [{ id: 2, name: "Julie Dupont" }, { id: 3, name: "Tom Lambert" }],
      pointage: { total: 5.5, total_label: "5,5 h", lignes: [{ id: 2, name: "Julie Dupont", first_name: "Julie", heures: 5.5, heures_label: "5,5 h" }] },
      projets: [
        {
          id: 7, name: "Forêt comestible d'Erpent", pole: POLE, starred: true,
          lignes: [{ genre: "objet", id: "o10", recording_id: 10, titre: "Plantation samedi", type: "Message", resume: "1 ajout", acteurs: "Julie Dupont", lien: { app: "/projects/7/messages/10" } }],
        },
        {
          id: 8, name: "Haie vive", pole: null, starred: false,
          lignes: [{ genre: "objet", id: "o11", recording_id: 11, titre: "Choix des essences", type: "Tâche", resume: "1 tâche terminée", acteurs: "Tom Lambert", lien: { v1: "/ouvrir/recording/11" } }],
        },
      ],
    },
  ],
  suite: { cursor_at: "2026-12-02T09:00:00.000000+01:00", cursor_id: 99, after_day: "2026-12-02" },
};

const PAGE_2: Donnees = {
  ...CHOIX,
  filtres: SANS_FILTRE,
  jours: [
    {
      date: "2026-12-02", suite: true, silence: 0, actifs: 1, personnes: [], pointage: null,
      projets: [{ id: 8, name: "Haie vive", pole: null, starred: false, lignes: [{ genre: "objet", id: "o12", recording_id: 12, titre: "Achat des plants", type: "Tâche", resume: "1 ajout", acteurs: "Tom Lambert", lien: { v1: "/ouvrir/recording/12" } }] }],
    },
    {
      date: "2026-11-20", suite: false, silence: 11, actifs: 1, personnes: [{ id: 3, name: "Tom Lambert" }], pointage: null,
      projets: [{ id: 8, name: "Haie vive", pole: null, starred: false, lignes: [{ genre: "geste", id: "e5", acteur: "Tom Lambert", texte: "a renommé le projet" }] }],
    },
  ],
  suite: null,
};

const VIDE: Donnees = { ...CHOIX, filtres: SANS_FILTRE, jours: [], suite: null };

function stub(reponse: (url: string) => Donnees | number) {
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
      return Promise.resolve(new Response(JSON.stringify({ hub_activity: structuredClone(r) }), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage(entree = "/activity/feed") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

function renderPageStub() {
  stub(() => PAGE_1);
  return renderPage();
}

describe("Activité du hub", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("rend les journées rangées par projet, le pointage, les liens, sans bouton d'écriture", async () => {
    const appels = stub(() => PAGE_1);
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Activité" })).toBeTruthy();
    expect(await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ })).toBeTruthy();
    expect(appels).toContain("/api/v1/my/hub/activity");
    const erpent = screen.getByRole("region", { name: "Forêt comestible d'Erpent" });
    expect(within(erpent).getByRole("link", { name: /Plantation samedi/ }).getAttribute("href")).toBe("/projects/7/messages/10");
    const haie = screen.getByRole("region", { name: "Haie vive" });
    expect(within(haie).getByRole("link", { name: /Choix des essences/ }).getAttribute("href")).toBe("/ouvrir/recording/11");
    expect(screen.getAllByText("5,5 h").length).toBeGreaterThan(0);
    expect(screen.getByText("2 personnes actives")).toBeTruthy();
    expect(screen.queryByRole("button", { name: /Effacer les filtres/ })).toBeNull();
  });

  it("« Voir plus » ramène la tranche suivante par curseur et recolle la journée coupée", async () => {
    const appels = stub((url) => (url.includes("cursor_id=99") ? PAGE_2 : PAGE_1));
    renderPage();
    await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ });
    fireEvent.click(screen.getByRole("button", { name: "Voir plus" }));
    await screen.findByText("Achat des plants");
    expect(appels.some((u) => u.includes("cursor_id=99") && u.includes("after_day=2026-12-02"))).toBe(true);
    expect(screen.getAllByRole("heading", { level: 2, name: /2 décembre 2026/ })).toHaveLength(1);
    const haie = screen.getAllByRole("region", { name: "Haie vive" })[0]!;
    expect(within(haie).getByText("Achat des plants")).toBeTruthy();
    expect(within(haie).getByText("Choix des essences")).toBeTruthy();
    expect(screen.getByText("Aucune activité pendant 11 jours")).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Voir plus" })).toBeNull();
  });

  it("les filtres passent dans l'URL et la requête ; « Effacer les filtres » les retire", async () => {
    const appels = stub(() => PAGE_1);
    const router = renderPage();
    await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ });

    const projet = screen.getByRole("combobox", { name: "Projet" });
    fireEvent.change(projet, { target: { value: "haie" } });
    fireEvent.click(await screen.findByRole("option", { name: "Haie vive" }));
    await waitFor(() => expect(router.state.location.search).toContain("project_id=8"));
    await waitFor(() => expect(appels.some((u) => u.includes("project_id=8"))).toBe(true));

    const personne = screen.getByRole("combobox", { name: "Personne" });
    fireEvent.change(personne, { target: { value: "tom" } });
    fireEvent.click(await screen.findByRole("option", { name: "Tom Lambert" }));
    await waitFor(() => expect(appels.some((u) => u.includes("project_id=8") && u.includes("person_id=3"))).toBe(true));

    fireEvent.change(screen.getByRole("searchbox", { name: "Filtrer…" }), { target: { value: "essences" } });
    await waitFor(() => expect(appels.some((u) => u.includes("q=essences"))).toBe(true));

    fireEvent.click(screen.getByRole("button", { name: "Effacer les filtres" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.queryByRole("button", { name: "Effacer les filtres" })).toBeNull();
  });

  it("le nom du projet est un lien vers le projet, avec l'étoile lue à voix haute si le projet est étoilé", async () => {
    stub(() => PAGE_1);
    renderPage();
    await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ });
    const erpent = screen.getByRole("region", { name: "Forêt comestible d'Erpent" });
    const lien = within(erpent).getByRole("link", { name: /Forêt comestible d'Erpent/ });
    expect(lien.getAttribute("href")).toBe("/projects/7");
    expect(within(lien).getByText("Projet étoilé")).toBeTruthy();
    const haie = screen.getByRole("region", { name: "Haie vive" });
    expect(within(haie).getByRole("link", { name: "Haie vive" }).getAttribute("href")).toBe("/projects/8");
    expect(within(haie).queryByText("Projet étoilé")).toBeNull();
  });

  it("l'espace final tapé dans « Filtrer… » survit à la mise à jour de l'URL", async () => {
    const router = renderPageStub();
    await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ });
    const champ = screen.getByRole("searchbox", { name: "Filtrer…" }) as HTMLInputElement;
    fireEvent.change(champ, { target: { value: "plan " } });
    await waitFor(() => expect(router.state.location.search).toBe("?q=plan"));
    expect(champ.value).toBe("plan ");
  });

  it("un lien avec filtres rouvre le fil filtré", async () => {
    const appels = stub(() => PAGE_1);
    renderPage("/activity/feed?project_id=7&person_id=2&q=plant");
    await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ });
    expect(appels.some((u) => u.includes("project_id=7") && u.includes("person_id=2") && u.includes("q=plant"))).toBe(true);
    expect((screen.getByRole("searchbox", { name: "Filtrer…" }) as HTMLInputElement).value).toBe("plant");
    expect(screen.getByRole("button", { name: "Effacer les filtres" })).toBeTruthy();
  });

  it("« ← L'essentiel » garde le projet et la personne", async () => {
    stub(() => PAGE_1);
    renderPage("/activity/feed?project_id=7&person_id=2&q=plant");
    await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ });
    expect(screen.getByRole("link", { name: "Essentiel" }).getAttribute("href")).toBe("/activity?project_id=7&person_id=2");
  });

  it("états vides : sans filtre, puis filtré", async () => {
    stub(() => VIDE);
    renderPage();
    expect(await screen.findByRole("heading", { level: 2, name: "Rien n'a encore bougé ici" })).toBeTruthy();
    cleanup();
    renderPage("/activity/feed?q=zzz");
    expect(await screen.findByRole("heading", { level: 2, name: "Aucune activité pour ces filtres" })).toBeTruthy();
  });

  it("un échec au premier chargement se dit, avec « Réessayer »", async () => {
    let n = 0;
    stub(() => (n++ < 1 ? 404 : PAGE_1));
    renderPage();
    const alerte = await screen.findByRole("alert");
    expect(alerte.textContent).toContain("Impossible de charger l'activité");
    fireEvent.click(screen.getByRole("button", { name: "Réessayer" }));
    expect(await screen.findByRole("heading", { level: 2, name: /2 décembre 2026/ })).toBeTruthy();
  });
});
