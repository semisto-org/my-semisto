import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calcul, FinancesDecide, FinancesUnitCosts } from "../../api/finances";
import { repondreSommaireVide } from "../../test/sommaireVide";

// Fictitious people and figures.
const me = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: ["financio"],
  },
};

const calcul = (title: string, result: string): Calcul => ({
  title, open_label: `Voir le calcul : ${title}`, lines: [], more: 0, more_text: null, hover_count: 5, hover_more_text: null,
  result: { op: "=", label: "Total", value: result, url: null, hint: null }, note: null, links: [], click_hint: "Cliquer pour le détail complet.",
});

const FRAME: FinancesDecide["frame"] = {
  structure_id: "1", structure_name: "Semisto ASBL", structures: [], empty: false, freshness: { state: "unknown" },
  nav: [{ key: "decide", label: "Décider", url: "/app/finances/decide?structure_id=1", current: true }], ask_url: null,
};

const DECIDE: FinancesDecide = {
  frame: FRAME, title: "Décider ensemble", subtitle: "Les signaux.",
  signals: {
    title: "Les signaux", none: "Aucun signal pour l'instant.",
    items: [
      {
        key: "late_receivables", level: "act", level_label: "À faire", title: "1 facture client a plus de 60 jours : 800 €", body: null,
        items: [{ label: "Facture 12 · Client Exemple", days: "75 jours de retard", amount: "800 €" }], moves: [{ label: "Un rappel suffit souvent.", url: null }],
      },
      {
        key: "missing_documents", level: "follow", level_label: "À suivre", title: "1 dépense de l'année n'a pas de justificatif", body: "Une pièce sans justificatif…",
        items: [], moves: [{ label: "Voir les pièces", url: "/app/finances/records?kind=expenses&structure_id=1" }],
      },
    ],
  },
  simulator: {
    title: "Et si… ?", hint: "Semisto ASBL · les trois prochains mois", spend: "Une dépense le mois prochain", spend_hint: "Du matériel…",
    extra: "Une recette en plus le mois prochain", extra_hint: "Un don…", margin: "Marge avant le seuil",
    ok: "On reste au-dessus du seuil. Point le plus bas : %{month}. On pourrait encore engager %{amount} sans le franchir.",
    below: "Il manque %{amount} pour rester au-dessus du seuil en %{month}.", threshold_label: "Seuil 10 000 €", method: "Solde de fin de mois projeté.",
    threshold_cents: 1_000_000, spend_max_cents: 1_000_000, extra_max_cents: 1_500_000, step_cents: 10_000,
    months: [{ label: "janvier 2027", end_cents: 1_500_000 }, { label: "février 2027", end_cents: 1_200_000 }, { label: "mars 2027", end_cents: 1_300_000 }],
  },
  actions: { title: "Une dépense à engager ?", body: "Le seuil est de 3 mois.", planned: "Signaler une dépense prévue", planned_url: "/app/finances/planned-expenses/new?structure_id=1", ask: "Poser la question à l'équipe", ask_url: "/messages/new" },
};

const COSTS: FinancesUnitCosts = {
  frame: { ...FRAME, nav: [{ key: "unit_costs", label: "Coûts et budget", url: "/app/finances/costs-and-budget?structure_id=1", current: true }] },
  title: "Coûts et budget", subtitle: "Ce que coûte ce qu'on fait.", no_data: "Pas encore de chiffres.",
  trainings: {
    title: "Une formation, par participant·e", hint: "Recettes et dépenses.",
    columns: { training: "Formation", participants: "Participant·es", revenue_pp: "Recette par pers.", cost_pp: "Coût par pers.", margin_pp: "Marge par pers." },
    rows: [
      {
        id: 4, name: "Initiation forêt comestible", url: "/projects/4/reporting", totals: "1 200 € de recettes · 900 € de dépenses", participants: "6",
        revenue_pp: { value: "200 €", calcul: calcul("Recette par pers.", "200 €") }, cost_pp: { value: "150 €", calcul: calcul("Coût par pers.", "150 €") },
        margin_pp: { value: "+50 €", negative: false, calcul: calcul("Marge par pers.", "+50 €") },
      },
      {
        id: 5, name: "Taille douce", url: "/projects/5/reporting", totals: "0 € de recettes · 80 € de dépenses", participants: "–",
        revenue_pp: { value: "–", calcul: null }, cost_pp: { value: "–", calcul: null }, margin_pp: { value: "–", negative: false, calcul: null },
      },
    ],
  },
  designs: {
    title: "Un m² de jardin-forêt conçu", hint: "Dépenses et heures.", none: "Aucun projet.", missing: "1 projet de design n'a pas de surface renseignée : il n'est pas compté.",
    columns: { project: "Projet", area: "Surface", expenses: "Dépenses", hours: "Heures", per_m2: "Par m²" },
    rows: [{ id: 7, name: "Jardin de l'école", url: "/projects/7/reporting", area: "1 200 m²", expenses: "1 850 €", hours: "13 h", per_m2: { value: "1,54 €/m²", calcul: calcul("Par m²", "1,54 €/m²") } }],
  },
  budget: {
    title: "Projet de budget 2027", export: "Exporter (CSV)", export_url: "/financio/budget?structure_id=1", hint: "Un point de départ pour l'AG.",
    poles: [{ label: "Design Lab", revenues: "Recettes 9 200 €", expenses: "Dépenses 1 850 €", result: "+7 350 €", negative: false, lines: [{ kind: "revenue", kind_label: "Recette", category: "Design", amount: "9 200 €" }] }],
  },
};

function stub(decide: FinancesDecide = DECIDE) {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(me);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/finances/decide")) return ok({ finances_decide: decide });
      if (url.includes("/my/finances/unit_costs")) return ok({ finances_unit_costs: COSTS });
      return ok({});
    }),
  );
  return urls;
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

describe("Finances, Décider ensemble", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the signals, each with its level and its moves, and the two gestures", async () => {
    const urls = stub();
    renderPage("/finances/decide?structure_id=1");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Décider ensemble" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(urls.some((u) => u.endsWith("/my/finances/decide?structure_id=1"))).toBe(true);
    const retard = screen.getByRole("article", { name: "1 facture client a plus de 60 jours : 800 €" });
    expect(within(retard).getByText("À faire")).toBeInTheDocument();
    expect(within(retard).getByText(/Facture 12 · Client Exemple/)).toBeInTheDocument();
    const pieces = screen.getByRole("article", { name: "1 dépense de l'année n'a pas de justificatif" });
    expect(within(pieces).getByRole("link", { name: "Voir les pièces" })).toHaveAttribute("href", "/finances/records?kind=expenses&structure_id=1");
    expect(screen.getByRole("link", { name: "Signaler une dépense prévue" })).toHaveAttribute("href", "/finances/planned-expenses/new?structure_id=1");
    expect(screen.getByRole("link", { name: "Poser la question à l'équipe" })).toHaveAttribute("href", "/messages/new");
  });

  it("« Et si… ? » moves the margin in the browser, and says when the threshold is crossed", async () => {
    stub();
    renderPage("/finances/decide?structure_id=1");
    const depense = await screen.findByRole("slider", { name: "Une dépense le mois prochain" });
    const marge = screen.getByTestId("finances-simulator-margin");
    // Point le plus bas : février, 12 000 € pour un seuil de 10 000 €.
    expect(within(marge).getByRole("status", { name: "Marge avant le seuil" })).toHaveTextContent("+2 000 €");
    expect(screen.getByTestId("finances-simulator-text")).toHaveTextContent("Point le plus bas : février 2027. On pourrait encore engager 2 000 €");

    fireEvent.change(depense, { target: { value: "3000" } });
    expect(depense).toHaveAttribute("aria-valuetext", "3 000 €");
    expect(marge).toHaveAttribute("data-state", "below");
    expect(within(marge).getByRole("status")).toHaveTextContent("−1 000 €");
    expect(screen.getByTestId("finances-simulator-text")).toHaveTextContent("Il manque 1 000 € pour rester au-dessus du seuil en février 2027.");
    expect(screen.getAllByTestId("finances-simulator-month").map((m) => m.textContent)).toEqual(["janvier 2027 : 12 000 €", "février 2027 : 9 000 €", "mars 2027 : 10 000 €"]);

    fireEvent.change(screen.getByRole("slider", { name: "Une recette en plus le mois prochain" }), { target: { value: "1500" } });
    expect(marge).toHaveAttribute("data-state", "ok");
    expect(within(marge).getByRole("status")).toHaveTextContent("+500 €");
  });

  it("no threshold: no draft, the rest is there", async () => {
    stub({ ...DECIDE, simulator: null });
    renderPage("/finances/decide?structure_id=1");
    await screen.findByRole("heading", { level: 2, name: "Les signaux" });
    expect(screen.queryByRole("slider")).toBeNull();
  });
});

describe("Finances, Coûts et budget", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the trainings and the m² with their details, the budget by pôle, the CSV left to Rails", async () => {
    const urls = stub();
    renderPage("/finances/costs-and-budget?structure_id=1");
    const formations = await screen.findByRole("region", { name: "Tableau : Une formation, par participant·e" });
    expect(urls.some((u) => u.endsWith("/my/finances/unit_costs?structure_id=1"))).toBe(true);
    expect(within(formations).getByRole("rowheader", { name: /Initiation forêt comestible/ })).toBeInTheDocument();
    expect(within(formations).getByRole("button", { name: /^\+50 €, Voir le calcul : Marge par pers\.$/ })).toBeInTheDocument();
    const taille = within(formations).getByRole("row", { name: /Taille douce/ });
    expect(within(taille).queryByRole("button")).toBeNull();
    expect(within(taille).getAllByText("aucun")).toHaveLength(4);

    const m2 = screen.getByRole("region", { name: "Tableau : Un m² de jardin-forêt conçu" });
    expect(within(m2).getByRole("button", { name: /^1,54 €\/m², Voir le calcul/ })).toBeInTheDocument();
    expect(screen.getByTestId("finances-design-m2-missing")).toHaveTextContent("n'est pas compté");

    const exporter = screen.getByRole("link", { name: "Exporter (CSV)" });
    expect(exporter).toHaveAttribute("href", "/financio/budget?structure_id=1");
    const pole = screen.getByText("Design Lab").closest("details")!;
    expect(pole.open).toBe(false);
    fireEvent.click(within(pole).getByText("Design Lab"));
    expect(within(pole).getByText("9 200 €")).toBeInTheDocument();
  });
});
