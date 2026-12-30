import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { RapportDesign } from "../../api/projectDesignReporting";
import type { ReportingDuProjet } from "../../api/projectReporting";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";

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

const RAPPORT: ReportingDuProjet = {
  projet: {
    id: 7,
    name: "Forêt comestible d'Erpent",
    hub_id: 1,
    kind: "Cercle",
    pole: { key: "heroes", label: "Food Forest Heroes", color: "#2f7d4f" },
    archived: false,
    design: false,
    academy: false,
  },
  onglets: { messages: true, taches: true, documents: false },
  heures: { total: 9.5, dans_le_forfait: 6, hors_forfait: 2, benevoles: 1.5 },
  finances: { revenues_cents: 45_000, expenses_cents: 12_050 },
  academy: null,
  pointages: [
    { id: 3, personne: "Léa Martin", date: "2026-12-02", description: null, heures: 1.5, nature: "benevole" },
    { id: 2, personne: "Tom Exemple", date: "2026-11-28", description: "Taille", heures: 2, nature: "hors_forfait" },
    { id: 1, personne: "Tom Exemple", date: "2026-11-02", description: null, heures: 6, nature: "facturable" },
  ],
  suivi_du_temps: true,
};

// Le rapport d'un projet de design, réduit à l'essentiel : sans offre ni recette.
const DESIGN: RapportDesign = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, interne: false, peut_ecrire: false, devis_saisi_cents: null },
  argent: {
    offre: null,
    devis_cents: null,
    facture_cents: 0,
    encaisse_cents: 0,
    recettes_rattachees: false,
    nombre_recettes: 0,
    contribution_cents: 0,
    contribution_taux: 0,
    prestations_cents: 0,
    alerte: null,
    depenses_cents: 0,
    depenses: [],
    marge_base_cents: 0,
    marge_cents: 0,
  },
  temps: {
    heures: { label: null, facturable: 0, hors_forfait: 0, semos: 0, total: 0 },
    part_prevue: null,
    par_heure_cents: null,
    taux_reference_cents: 6_000,
    valeur_hors_forfait_cents: 0,
    par_personne: [],
    par_phase: [],
    par_mois: [],
  },
};

function stub(reponse: ReportingDuProjet | number, echecs = 0) {
  const appels: string[] = [];
  let restants = echecs;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/reporting/design"))
        return Promise.resolve(new Response(JSON.stringify({ project_design_reporting: structuredClone(DESIGN) }), { status: 200 }));
      if ((restants > 0 || typeof reponse === "number") && url.includes("/reporting")) {
        restants -= 1;
        const statut = typeof reponse === "number" && restants < 0 ? reponse : 500;
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: statut }));
      }
      return Promise.resolve(new Response(JSON.stringify({ project_reporting: structuredClone(reponse) }), { status: 200 }));
    }),
  );
  return appels;
}

function renderPage(entree = "/projects/7/reporting") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

// Une tuile : son libellé (dt) et sa valeur (dd).
const tuile = (libelle: string) => screen.getByText(libelle, { selector: "dt" }).nextElementSibling?.textContent;

describe("Reporting d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en-tête, onglets avec Reporting courant, le titre prend le focus, lien vers la v1", async () => {
    const appels = stub(RAPPORT);
    renderPage();
    await attendreFocus("heading", { name: "Forêt comestible d'Erpent" });
    expect(appels).toContain("/api/v1/my/projects/7/reporting");
    const nav = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(
      within(nav)
        .getAllByRole("link")
        .map((l) => l.textContent),
    ).toEqual(["Accueil du projet", "Messages", "Tâches", "Reporting"]);
    expect(within(nav).getByRole("link", { name: "Reporting" }).getAttribute("aria-current")).toBe("page");
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    // Lecture seule : aucun bouton.
    expect(within(screen.getByRole("main")).queryAllByRole("button")).toEqual([]);
  });

  it("les quatre tuiles d'heures et les deux de la compta, avec la convention HT", async () => {
    stub(RAPPORT);
    renderPage();
    await screen.findByText("Heures totales");
    expect(tuile("Heures totales")).toBe("9,5");
    expect(tuile("Facturables · dans le forfait")).toBe("6");
    expect(tuile("Hors forfait")).toBe("2");
    expect(tuile("Heures bénévoles")).toBe("1,5");
    expect(tuile("Recettes (compta)")?.replace(/\s/g, " ")).toBe("450,00 €");
    expect(tuile("Dépenses (compta)")?.replace(/\s/g, " ")).toBe("120,50 €");
    expect(screen.getByText("Montants HT : ventilations par projet (Administratif).")).toBeTruthy();
    expect(screen.queryByText(/Academy/)).toBeNull();
  });

  it("« Temps passé » : qui, quand, quoi, combien et la nature, comme la v1 ; la saisie ouvre « Mes heures » réglé sur le projet", async () => {
    stub(RAPPORT);
    renderPage();
    const lignes = await screen.findAllByTestId("reporting-pointage");
    // Dates au format des listes : « 2 déc. » cette année, avec l'année sinon.
    const an = (j: string) => (new Date().getFullYear() === 2026 ? j : `${j} 2026`);
    expect(lignes.map((l) => l.textContent)).toEqual([
      `LMLéa Martin · ${an("2 déc.")}1,5 h · bénévole`,
      `TETom Exemple · ${an("28 nov.")} · Taille2 h · Facturable · hors forfait`,
      `TETom Exemple · ${an("2 nov.")}6 h · facturable`,
    ]);
    // Plus de renvoi vers la v1 : « Mes heures » (Nouveau timesheet), réglé sur ce projet.
    expect(screen.getByRole("link", { name: "Saisir du temps" }).getAttribute("href")).toBe("/my/timesheets?project=7");
  });

  it("sans pointage, et le suivi coupé : la phrase de la v1, pas de saisie", async () => {
    stub({ ...RAPPORT, pointages: [], suivi_du_temps: false });
    renderPage();
    expect(await screen.findByText("Aucun temps enregistré.")).toBeTruthy();
    expect(screen.getByTestId("reporting-suivi-desactive").textContent).toBe(
      "Le suivi du temps est désactivé pour ce projet. Un·e admin peut l'activer dans les réglages du projet.",
    );
    expect(screen.queryByRole("link", { name: "Saisir du temps" })).toBeNull();
  });

  it("un projet de design : pas de tuiles de compta, son rapport (argent et temps) à la place", async () => {
    const appels = stub({ ...RAPPORT, projet: { ...RAPPORT.projet, design: true }, finances: null });
    renderPage();
    expect(await screen.findByTestId("reporting-design-money")).toBeTruthy();
    expect(screen.getByTestId("reporting-design-time")).toBeTruthy();
    expect(appels.some((u) => u.endsWith("/my/projects/7/reporting/design"))).toBe(true);
    expect(screen.queryByText("Recettes (compta)")).toBeNull();
    expect(screen.queryByTestId("reporting-design")).toBeNull();
    // Le temps passé de la v1 reste sous le rapport, comme sur l'écran v1.
    expect(screen.getByRole("heading", { name: "Temps passé" })).toBeTruthy();
  });

  it("un projet qui n'est pas de design ne demande pas le rapport design", async () => {
    const appels = stub(RAPPORT);
    renderPage();
    await screen.findByText("Recettes (compta)");
    expect(appels.some((u) => u.includes("/reporting/design"))).toBe(false);
  });

  it("une session Academy : inscrits, encaissé, adhésions et places par catégorie", async () => {
    stub({
      ...RAPPORT,
      projet: { ...RAPPORT.projet, academy: true },
      academy: {
        participants: 12,
        encaisse_cents: 360_000,
        adhesions: 3,
        categories: [
          { label: "Plein tarif", prises: 8, quota: 10 },
          { label: "Solidaire", prises: 4, quota: null },
        ],
      },
    });
    renderPage();
    const section = (await screen.findByRole("heading", { level: 2, name: "Academy : inscriptions" })).closest("section") as HTMLElement;
    expect(section.textContent?.replace(/\s/g, " ")).toContain("12 participant(s) · recettes encaissées : 3 600,00 €");
    expect(within(section).getByText("dont adhésions ASBL : 3 × 1 €")).toBeTruthy();
    expect(
      within(section)
        .getAllByRole("listitem")
        .map((li) => li.textContent),
    ).toEqual(["Plein tarif : 8/10", "Solidaire : 4"]);
  });

  it("une seule adhésion se dit au singulier", async () => {
    stub({ ...RAPPORT, academy: { participants: 1, encaisse_cents: 0, adhesions: 1, categories: [] } });
    renderPage();
    expect(await screen.findByText("dont adhésion ASBL : 1 × 1 €")).toBeTruthy();
  });

  it("404 : introuvable, sans réessayer", async () => {
    stub(404);
    renderPage();
    expect(await screen.findByText(/introuvable, ou tu n'as pas accès à son reporting/)).toBeTruthy();
    expect(screen.queryByRole("button", { name: "Réessayer" })).toBeNull();
    await attendreFocus("heading", { name: "Reporting" });
  });

  it("erreur serveur : Réessayer recharge et rend le focus au titre", async () => {
    stub(RAPPORT, 3);
    renderPage();
    const reessayer = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    await attendreFocus("heading", { name: "Reporting" });
    fireEvent.click(reessayer);
    const titre = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    await waitFor(() => expect(document.activeElement).toBe(titre));
  });
});
