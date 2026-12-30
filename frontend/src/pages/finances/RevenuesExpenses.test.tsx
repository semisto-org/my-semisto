import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Calculation, FinancesLedger, FinancesRecords } from "../../api/finances";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Fictitious person, figures and suppliers.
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

const FRAME: FinancesLedger["frame"] = {
  structure_id: "1", structure_name: "Semisto ASBL", structures: [], empty: false, freshness: { state: "unknown" },
  nav: [{ key: "ledger", label: "Recettes et dépenses", url: "/app/finances/ledger?structure_id=1", current: true }],
  ask_url: null,
};

const PERIODS: FinancesLedger["periods"] = {
  label: "Période",
  items: [
    { key: "ytd", label: "2026 à date", current: true },
    { key: "last_year", label: "2025", current: false },
    { key: "rolling", label: "12 derniers mois", current: false },
  ],
};

const LEDGER: FinancesLedger = {
  frame: FRAME, title: "Recettes et dépenses", subtitle: "Hors TVA.", periods: PERIODS,
  totals: [
    { key: "revenues", label: "Recettes", value: "14 200 €", negative: false, sub: "+12 % par rapport à 12 680 €", calcul: calculation("Recettes", "14 200 €") },
    { key: "expenses", label: "Dépenses", value: "3 950 €", negative: false, sub: "Rien à comparer", calcul: calculation("Dépenses", "3 950 €") },
    { key: "result", label: "Résultat", value: "−250 €", negative: true, sub: "+800 € l'an dernier", calcul: calculation("Résultat", "−250 €") },
  ],
  hundred: [
    { key: "revenues", title: "Pour 100 € reçus", empty: "Rien.", parts: [{ label: "Design", share: 65, unclassified: false }, { label: "Non classé", share: 35, unclassified: true }] },
    { key: "expenses", title: "Pour 100 € dépensés", empty: "Rien à montrer sur cette période.", parts: [] },
  ],
  lines: [
    {
      key: "expenses", title: "Où va l'argent", previous: "même période l'an dernier", all_pieces: "Toutes les pièces",
      all_pieces_url: "/app/finances/records?kind=expenses&period=ytd&structure_id=1", coverage: "12 % des dépenses de la période n'ont pas de catégorie.",
      items: [{ label: "Plants", unclassified: false, url: "/app/finances/records?category=Plants&kind=expenses&period=ytd&structure_id=1", delta: "+20 %", delta_tone: "bad", value: "1 850 €", calcul: calculation("Plants", "1 850 €"), bar: 100, previous_bar: 80 }],
    },
  ],
  team: {
    title: "Prestations et heures, par personne", hint: "Ce que l'ASBL a payé.", empty: "Rien.",
    columns: { person: "Personne", paid: "Prestations payées", billable: "Heures facturables", semos: "Heures en Semos" }, not_member: "fournisseur",
    rows: [{ name: "Tom Exemple", member: true, paid: "600 €", paid_calcul: calculation("Tom Exemple", "600 €"), billable: "8 h", semos: "–" }],
  },
};

const record = (id: number, name: string): FinancesRecords["pieces"][number] => ({
  id, date: "5 nov.", name, who: "Fournisseur Exemple", poles: "Design Lab", category: "Plants", amount: "100 €",
  document: id === 1 ? { label: "Ouvrir", url: "/rails/active_storage/blobs/x/facture.pdf" } : null, missing: id === 1 ? null : "Manquant",
});

const pageRecords = (search: URLSearchParams): FinancesRecords => {
  const page = Number(search.get("page") ?? 1);
  const filter = search.get("category") ?? "";
  return {
    frame: FRAME, title: "Les pièces", subtitle: "En lecture.", periods: PERIODS,
    kinds: [
      { key: "expenses", label: "Dépenses", current: (search.get("kind") ?? "expenses") === "expenses" },
      { key: "revenues", label: "Recettes", current: search.get("kind") === "revenues" },
    ],
    filters: {
      category: { label: "Catégorie", all: "Toutes les catégories", current: filter, options: [{ value: "none", label: "Non classé" }, { value: "Plants", label: "Plants" }] },
      pole: { label: "Pôle", all: "Tous les pôles", current: search.get("pole") ?? "", options: [{ value: "none", label: "Sans pôle" }, { value: "3", label: "Design Lab" }] },
      clear: "Retirer le filtre",
    },
    summary: filter ? "1 pièce · 100 €" : `31 pièces · 3 100 €`,
    columns: { date: "Date", label: "Libellé", who: "Fournisseur", pole: "Pôle", category: "Catégorie", amount: "Montant HT", document: "Justificatif" },
    empty: "Rien à montrer sur cette période.",
    pieces: filter ? [record(1, "Plants")] : page === 1 ? [record(1, "Plants"), record(2, "Assurance")] : [record(31, "Dernière")],
    pagination: { label: "Pages", page, pages: filter ? 1 : 2, text: `Page ${page} sur ${filter ? 1 : 2}` },
  };
};

function stub() {
  const urls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      urls.push(url);
      const ok = (body: unknown) => Promise.resolve(new Response(JSON.stringify(body), { status: 200 }));
      if (url.endsWith("/me")) return ok(me);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/finances/ledger")) {
        const period = new URL(url, "http://x").searchParams.get("period") ?? "ytd";
        return ok({ finances_ledger: { ...LEDGER, periods: { ...PERIODS, items: PERIODS.items.map((p) => ({ ...p, current: p.key === period })) } } });
      }
      if (url.includes("/my/finances/records")) return ok({ finances_pieces: pageRecords(new URL(url, "http://x").searchParams) });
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

describe("Finances, Recettes et dépenses", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the period, the totals with their details, « pour 100 € », the categories opening their pieces, the team", async () => {
    const urls = stub();
    renderPage("/finances/ledger?structure_id=1&period=ytd");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Recettes et dépenses" });
    await waitFor(() => expect(h1).toHaveFocus());
    expect(urls.some((u) => u.endsWith("/my/finances/ledger?structure_id=1&period=ytd"))).toBe(true);
    const periods = screen.getByRole("group", { name: "Période" });
    expect(within(periods).getByRole("link", { name: "2026 à date" })).toHaveAttribute("aria-current", "true");
    expect(within(periods).getByRole("link", { name: "2025" })).toHaveAttribute("href", "/finances/ledger?structure_id=1&period=last_year");
    expect(screen.getByRole("button", { name: /^−250 €, Voir le calcul : Résultat$/ })).toBeInTheDocument();
    expect(screen.getByRole("img", { name: "Design 65 €, Non classé 35 €" })).toBeInTheDocument();
    expect(screen.getByText("Rien à montrer sur cette période.")).toBeInTheDocument();
    const goes = screen.getByRole("region", { name: "Où va l'argent" });
    expect(within(goes).getByRole("link", { name: "Plants" })).toHaveAttribute("href", "/finances/records?category=Plants&kind=expenses&period=ytd&structure_id=1");
    expect(within(goes).getByText("+20 %")).toHaveClass("text-ton-erreur");
    expect(within(goes).getByRole("link", { name: "Toutes les pièces" })).toBeInTheDocument();
    const team = screen.getByRole("table");
    expect(within(team).getByRole("rowheader", { name: "Tom Exemple" })).toBeInTheDocument();

    // Une autre période est dite une fois ses chiffres arrivés.
    expect(screen.getByTestId("finances-periods-status")).toHaveTextContent("");
    fireEvent.click(within(periods).getByRole("link", { name: "2025" }));
    await waitFor(() => expect(screen.getByTestId("finances-periods-status")).toHaveTextContent("Période : 2025"));
    expect(within(periods).getByRole("link", { name: "2025" })).toHaveAttribute("aria-current", "true");
  });
});

describe("Finances, Les pièces", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("lists the pieces with their document, filters by a searchable category, and says the new total", async () => {
    const urls = stub();
    const router = renderPage("/finances/records?structure_id=1&kind=expenses&period=ytd");
    await screen.findByRole("heading", { level: 2, name: "31 pièces · 3 100 €" });
    expect(screen.getByRole("link", { name: "Dépenses" })).toHaveAttribute("aria-current", "page");
    const table = screen.getByRole("table");
    expect(within(table).getByRole("link", { name: /^Ouvrir\s*le justificatif de Plants \(nouvel onglet\)$/ })).toHaveAttribute("target", "_blank");
    expect(within(table).getByText("Manquant")).toBeInTheDocument();

    const category = screen.getByRole("combobox", { name: "Catégorie" });
    fireEvent.change(category, { target: { value: "pla" } });
    fireEvent.click(await screen.findByRole("option", { name: "Plants" }));
    await waitFor(() => expect(router.state.location.search).toBe("?structure_id=1&kind=expenses&period=ytd&category=Plants"));
    await waitFor(() => expect(screen.getByTestId("finances-pieces-status")).toHaveTextContent("1 pièce · 100 €"));
    expect(urls.some((u) => u.includes("category=Plants"))).toBe(true);
    fireEvent.click(screen.getByRole("button", { name: "Retirer le filtre" }));
    await waitFor(() => expect(router.state.location.search).toBe("?structure_id=1&kind=expenses&period=ytd"));
    // Le bouton a disparu avec le filtre : le focus va aux résultats, jamais sur BODY.
    expect(screen.queryByRole("button", { name: "Retirer le filtre" })).toBeNull();
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "31 pièces · 3 100 €" })).toHaveFocus());
  });

  it("pagination: the next page moves the focus to the results and says them", async () => {
    stub();
    const router = renderPage("/finances/records?structure_id=1");
    await screen.findByRole("heading", { level: 2, name: "31 pièces · 3 100 €" });
    const pages = screen.getByRole("navigation", { name: "Pages" });
    expect(within(pages).queryByRole("link", { name: "Page précédente" })).toBeNull();
    fireEvent.click(within(pages).getByRole("link", { name: "Page suivante" }));
    await waitFor(() => expect(router.state.location.search).toBe("?structure_id=1&page=2"));
    await screen.findByText("Dernière", { selector: "td" });
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "31 pièces · 3 100 €" })).toHaveFocus());
  });
});
