import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calculation, FinancesMethod, FinancesMileage } from "../../api/finances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Fictitious people and figures.
const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["financio"],
  },
};

const calculation = (title: string, result: string): Calculation => ({
  title, open_label: `Voir le calcul : ${title}`, lines: [], more: 0, more_text: null, hover_count: 5, hover_more_text: null,
  result: { op: "=", label: "Total", value: result, url: null, hint: null }, note: null, links: [], click_hint: "Cliquer pour le détail complet.",
});

const FRAME: FinancesMileage["frame"] = {
  structure_id: "1", structure_name: "Semisto ASBL", structures: [], empty: false, freshness: { state: "unknown" },
  nav: [{ key: "mileage", label: "Nos kilomètres", url: "/app/finances/mileage?structure_id=1", current: true }], ask_url: null,
};

const PERIODS: FinancesMileage["periods"] = {
  label: "Période",
  items: [{ key: "ytd", label: "2026 à date", current: false }, { key: "rolling", label: "12 derniers mois", current: true }],
};

const MILEAGE: FinancesMileage = {
  frame: FRAME, title: "Nos kilomètres", subtitle: "Les km de nos missions.", periods: PERIODS, empty: null,
  kpis: [
    { key: "km", label: "Kilomètres", value: "320 km", sub: "3 trajets", tone: null, calcul: null },
    { key: "cost", label: "Coût au tarif du hub", value: "134 €", sub: "0,42 € par km", tone: "minus", calcul: calculation("Coût des déplacements", "134 €") },
    { key: "co2", label: "CO₂ estimé", value: "≈ 54 kg", sub: "à 170 g par km", tone: null, calcul: null },
    { key: "shared", label: "Km partageables", value: "80 km", sub: "1 jour à plusieurs voitures", tone: "plus", calcul: null },
  ],
  months: {
    title: "Kilomètres par mois", hint: "Un repère.", legend: [{ label: "Design Lab", color: "#6d7a00" }, { label: "Sans pôle (QG, événements)", color: null }],
    items: [
      { month: "oct", label: "octobre 2026", km: null, per_hour: null, parts: [] },
      { month: "nov", label: "novembre 2026", km: "320 km", per_hour: "9,2 km/h", parts: [{ label: "Design Lab", color: "#6d7a00", km: "240 km", height: 112 }, { label: "Sans pôle (QG, événements)", color: null, km: "80 km", height: 38 }] },
    ],
  },
  missions: {
    title: "Les missions qui nous font rouler", no_hours: "aucune heure déclarée",
    columns: { mission: "Mission", pole: "Pôle", km: "Km", trips: "Trajets", per_trip: "Km par trajet", hours: "Heures", per_hour: "Km par heure de mission" },
    rows: [
      { name: "Jardin de l'école", pole: "Design Lab", km: "240", trips: "2", per_trip: "120 km", hours: "26 h", per_hour: "9,2", per_hour_bar: 100 },
      { name: "Fête du QG", pole: "Sans pôle (QG, événements)", km: "80", trips: "1", per_trip: "80 km", hours: "0 h", per_hour: null, per_hour_bar: null },
    ],
  },
  drivers: { title: "Qui prend sa voiture", rate: "à 0,42 € par km", hint: "Montant indicatif.", items: [{ name: "Tom Exemple", trips: "2 trajets", km: "240 km", amount: "101 €", bar: 100 }] },
  shared: {
    title: "Plusieurs voitures, même mission", hint: "1 jour où plusieurs voitures sont allées sur la même mission.", columns: { day: "Jour", mission: "Mission", avoidable: "Évitables" },
    items: [{ day: "12 nov.", mission: "Jardin de l'école", cars: "2 voitures", avoidable: "80 km" }],
  },
  coverage: "25 % des km n'ont pas de pôle.",
};

const METHOD: FinancesMethod = {
  frame: { ...FRAME, nav: [{ key: "method", label: "Méthode", url: "/app/finances/method?structure_id=1", current: true }] },
  title: "Comment lire ces chiffres", subtitle: "Les sources.",
  sources: {
    title: "D'où viennent les chiffres",
    items: [
      { key: "bank", name: "La banque", what: "Les relevés importés.", state: "fresh", last: "Dernier relevé le 2 décembre 2026" },
      { key: "billit", name: "Billit", what: "Les factures.", state: "never", last: "Jamais importé" },
    ],
  },
  bridge: {
    title: "Le pont avec Administratif", intro: "Au centime.", note: "Le pont se referme.",
    columns: { step: "Étape", revenues: "Recettes", expenses: "Dépenses" },
    rows: [
      { key: "admin", label: "Administratif, TVA comprise", total: false, revenues: "15 200 €", expenses: "5 150 €" },
      { key: "unrealized", label: "Les dépenses prévues", total: false, revenues: "0 €", expenses: "− 1 200 €" },
      { key: "lens", label: "Ce que montre la lentille", total: true, revenues: "15 200 €", expenses: "3 950 €" },
    ],
  },
  conventions: { title: "Les conventions", items: [{ title: "Hors TVA", body: "Le résultat est hors TVA." }] },
  shows: { title: "Ce que l'écran montre", items: ["Les noms des personnes, pas leurs soldes."] },
  accounts: { title: "Deux ASBL", body: "Des comptes séparés." },
  glossary: { title: "Le lexique", items: [{ term: "Trésorerie", definition: "Ce qu'on a en banque." }] },
};

function stub(mileage: FinancesMileage = MILEAGE) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/finances/mileage")) return ok({ finances_mileage: mileage });
      if (url.includes("/my/finances/method")) return ok({ finances_method: METHOD });
      return ok({});
    }),
  );
  return urls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Finances, Nos kilomètres", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the four figures, the months that read themselves, the missions, the drivers, the shared days", async () => {
    const urls = stub();
    const router = renderPage("/finances/mileage?structure_id=1&period=rolling");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Nos kilomètres" });
    await waitFor(() => expect(h1).toHaveFocus());
    await screen.findByTestId("finances-km-cost");
    expect(urls.some((u) => u.endsWith("/my/finances/mileage?structure_id=1&period=rolling"))).toBe(true);
    expect(within(screen.getByTestId("finances-km-cost")).getByRole("button", { name: /^134 €, Voir le calcul/ })).toBeInTheDocument();

    const month = screen.getByRole("region", { name: "Graphique : Kilomètres par mois" });
    const [octobre, novembre] = within(month).getAllByRole("listitem");
    expect(within(octobre!).getByText("octobre 2026 : 0 km")).toHaveClass("sr-only");
    expect(within(novembre!).getByText("novembre 2026 : 320 km, 9,2 km/h")).toHaveClass("sr-only");
    expect(screen.getByRole("list", { name: "Légende" })).toHaveTextContent("Sans pôle (QG, événements)");

    const missions = screen.getByRole("region", { name: "Tableau : Les missions qui nous font rouler" });
    expect(within(missions).getByRole("rowheader", { name: "Jardin de l'école" })).toBeInTheDocument();
    expect(within(missions).getByText("aucune heure déclarée")).toBeInTheDocument();
    expect(screen.getByRole("region", { name: "Qui prend sa voiture" })).toHaveTextContent("Tom Exemple");
    expect(screen.getByRole("region", { name: "Plusieurs voitures, même mission" })).toHaveTextContent("80 km");
    expect(screen.getByText("25 % des km n'ont pas de pôle.")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("link", { name: "2026 à date" }));
    await waitFor(() => expect(router.state.location.search).toBe("?structure_id=1&period=ytd"));
  });

  it("a period without km says so, and nothing else", async () => {
    stub({ frame: FRAME, title: "Nos kilomètres", subtitle: "", periods: PERIODS, empty: "Aucun kilomètre déclaré sur cette période." });
    renderPage("/finances/mileage?structure_id=1");
    await screen.findByText("Aucun kilomètre déclaré sur cette période.");
    expect(screen.queryByRole("region", { name: /Graphique/ })).toBeNull();
  });
});

describe("Finances, Comment lire ces chiffres", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the sources, the bridge as a table that names each amount, the conventions and the glossary", async () => {
    stub();
    renderPage("/finances/method?structure_id=1");
    const bridge = await screen.findByRole("table", { name: "Le pont avec Administratif" });
    expect(within(bridge).getAllByRole("columnheader").map((c) => c.textContent)).toEqual(["Étape", "Recettes", "Dépenses"]);
    const lens = within(bridge).getByRole("row", { name: /Ce que montre la lentille/ });
    // Sous `sm`, chaque montant porte son étiquette à l'écran, cachée aux lecteurs d'écran (l'en-tête de colonne la dit).
    const cells = within(lens).getAllByRole("cell");
    expect(cells.map((c) => c.lastElementChild?.textContent)).toEqual(["15 200 €", "3 950 €"]);
    expect(cells.map((c) => c.firstElementChild?.getAttribute("aria-hidden"))).toEqual(["true", "true"]);
    expect(screen.getByTestId("finances-source-billit")).toHaveTextContent("Jamais importé");
    expect(screen.getByText("Ce qu'on a en banque.")).toBeInTheDocument();
  });
});
