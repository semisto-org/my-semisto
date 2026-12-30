import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calculation, FinancesPoles } from "../../api/finances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Fictitious person and figures.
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

const FRAME: FinancesPoles["frame"] = {
  structure_id: "1", structure_name: "Semisto ASBL", structures: [], empty: false, freshness: { state: "unknown" },
  nav: [{ key: "poles", label: "Pôles", url: "/app/finances/poles?structure_id=1", current: true }], ask_url: null,
};

const PERIODS: FinancesPoles["periods"] = { label: "Période", items: [{ key: "ytd", label: "2026 à date", current: true }] };

const POTS: FinancesPoles["pots"] = {
  title: "Les pots", hint: "Des enveloppes suivies ici.", empty: "Aucun bilan clôturé sur cette période : les pots n'ont encore rien reçu.", any: true,
  items: [
    { kind: "common", label: "Pot commun", value: "1 200 €", negative: false, closings: "2 bilans clôturés" },
    { kind: "pole", label: "Pot Academy", value: "−50 €", negative: true, closings: "1 bilan clôturé" },
  ],
};

const PAGE: FinancesPoles = {
  frame: FRAME, title: "Qui fait vivre quoi", subtitle: "Ce que chaque pôle rapporte.", periods: PERIODS, pots: POTS,
  waterfall: {
    title: "De la contribution des pôles au résultat", hint: "Chaque barre verte…", height: 240, zero: 60,
    coverage: ["30 % des recettes de la période n'ont pas de pôle."],
    bars: [
      { label: "Design Lab", kind: "pole", value: "+7 350 €", negative: false, bottom: 60, height: 120, value_bottom: 184, calcul: calculation("Design Lab", "7 350 €") },
      { label: "Frais communs", kind: "common", value: "−600 €", negative: true, bottom: 170, height: 10, value_bottom: 184, calcul: calculation("Frais communs", "600 €") },
      { label: "Résultat", kind: "result", value: "+6 750 €", negative: false, bottom: 60, height: 110, value_bottom: 174, calcul: calculation("Résultat", "6 750 €") },
    ],
  },
  cards: [
    {
      id: 3, label: "Design Lab", unlinked: false, unlinked_text: null,
      figures: [
        { key: "revenues", label: "Recettes", value: "9 200 €", calcul: calculation("Recettes Design Lab", "9 200 €") },
        { key: "direct", label: "Dépenses directes", value: "1 850 €", calcul: calculation("Dépenses Design Lab", "1 850 €") },
        { key: "contribution", label: "Contribution", value: "+7 350 €", calcul: calculation("Contribution Design Lab", "7 350 €") },
      ],
      hours: { text: "Temps déclaré : 13 h", split: "10 h facturables · 3 h en Semos", billable_bar: 77, semos_bar: 23, per_hour_label: "Contribution par heure passée", per_hour: "565 €/h", per_hour_calcul: calculation("Par heure", "565 €/h") },
    },
    {
      id: 4, label: "Pépinière-école", unlinked: true, unlinked_text: "Aucune recette rattachée à ce pôle sur la période.",
      figures: [
        { key: "revenues", label: "Recettes", value: "–", calcul: null },
        { key: "direct", label: "Dépenses directes", value: "0 €", calcul: null },
        { key: "contribution", label: "Contribution", value: "–", calcul: null },
      ],
      hours: null,
    },
  ],
  common: {
    title: "Les frais communs, ligne par ligne", hint: "Ce que personne ne facture.", total: "600 €",
    items: [{ label: "Assurances", value: "600 €", share: "100 % des frais communs", url: "/app/finances/records?category=Assurances&kind=expenses&period=ytd&pole=none&structure_id=1" }],
  },
};

function stub(page: FinancesPoles) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/finances/poles")) return ok({ finances_poles: page });
      return ok({});
    }),
  );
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

describe("Finances, Qui fait vivre quoi", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the waterfall in reading order, the pôle cards, the common costs opening their pieces, the pots", async () => {
    stub(PAGE);
    renderPage("/finances/poles?structure_id=1");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Qui fait vivre quoi" });
    await waitFor(() => expect(h1).toHaveFocus());

    const cascade = screen.getByRole("region", { name: "Graphique : De la contribution des pôles au résultat" });
    const steps = within(cascade).getAllByRole("listitem");
    expect(steps).toHaveLength(3);
    expect(within(steps[0]!).getByText("Design Lab")).toBeInTheDocument();
    expect(within(steps[2]!).getByText("Résultat")).toBeInTheDocument();
    expect(within(steps[2]!).getByRole("button", { name: /^\+6 750 €, Voir le calcul : Résultat$/ })).toBeInTheDocument();
    // Le nom de la marche vient avant son montant dans l'ordre de lecture.
    expect(steps[2]!.textContent?.startsWith("Résultat")).toBe(true);
    expect(screen.getByText("30 % des recettes de la période n'ont pas de pôle.")).toBeInTheDocument();

    const design = screen.getByRole("region", { name: "Design Lab" });
    expect(within(design).getAllByRole("term").map((t) => t.textContent)).toEqual(["Recettes", "Dépenses directes", "Contribution"]);
    expect(within(design).getByRole("button", { name: /^9 200 €, Voir le calcul/ })).toBeInTheDocument();
    expect(within(design).getByText("Temps déclaré : 13 h")).toBeInTheDocument();
    const nursery = screen.getByRole("region", { name: "Pépinière-école" });
    expect(within(nursery).queryByRole("button")).toBeNull();
    expect(within(nursery).getByText("Aucune recette rattachée à ce pôle sur la période.")).toBeInTheDocument();
    // « – » se dit « aucun ».
    expect(within(nursery).getAllByRole("definition").map((d) => d.textContent)).toEqual(["–aucun", "0 €", "–aucun"]);

    const shared = screen.getByRole("region", { name: "Les frais communs, ligne par ligne" });
    expect(within(shared).getByRole("link", { name: /Assurances/ })).toHaveAttribute(
      "href",
      "/finances/records?category=Assurances&kind=expenses&period=ytd&pole=none&structure_id=1",
    );
    const pots = screen.getByRole("region", { name: "Les pots" });
    expect(within(pots).getByText("−50 €")).toHaveClass("text-ton-erreur");
  });

  it("an empty structure: no waterfall, but the pots still say what they hold", async () => {
    stub({ ...PAGE, frame: { ...FRAME, empty: true }, waterfall: undefined, cards: undefined, common: undefined, pots: { ...POTS, any: false, items: [] } });
    renderPage("/finances/poles?structure_id=2");
    await screen.findByText("Aucun bilan clôturé sur cette période : les pots n'ont encore rien reçu.");
    expect(screen.queryByRole("region", { name: /Graphique/ })).toBeNull();
  });
});
