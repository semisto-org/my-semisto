import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { CashRegister, TransactionRow } from "../../api/administrationCashRegister";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const LABELS: Record<string, string> = {
  date: "Date",
  counterpart: "Tiers",
  memo: "Libellé",
  category: "Catégorie",
  credit: "Entrée",
  debit: "Sortie",
  reconciliation: "Rapprochement",
  source: "Origine",
};

const row = (id: number, extra: Partial<TransactionRow> = {}): TransactionRow => ({
  id,
  date: "2026-03-10",
  amount_cents: -1_250,
  counterpart: `Tiers ${id}`,
  memo: "Timbres",
  category: "Fournitures",
  status: "unmatched",
  source: "manual",
  cash_account_id: 7,
  direction: "out",
  source_kind: "manual",
  reconciled_document: null,
  frozen: null,
  fiscal_locked: false,
  edit_fields: ["date", "cash_account_id", "counterpart", "memo", "category", "credit", "debit"],
  deletable: true,
  ...extra,
});

const CASH_REGISTER: CashRegister = {
  context: {
    structures: [
      { id: 1, name: "Semisto ASBL" },
      { id: 2, name: "Asso Exemple" },
    ],
    structure: { id: 1, name: "Semisto ASBL" },
    fiscal_year: 2026,
    fiscal_years: [{ year: 2026, closing: false }],
    admin: true,
  },
  bar: {
    home: { key: "overview", label: "Accueil", url: "/app/administration" },
    groups: [
      {
        key: "argent",
        label: "Argent",
        entries: [
          {
            key: "caisse",
            label: "Caisse",
            url: "/app/administration/cash?fiscal_year=2026",
            badge: null,
          },
        ],
      },
    ],
    settings: [],
  },
  cash_register: { id: 7, name: "Caisse", structure_id: 1 },
  balance: { cents: 8_750, entries: 20_000, exits: 11_250, negatif: false },
  period: { from: "2026-01-01", until: "2026-12-31" },
  totals: { number: 3, entries: 10_000, exits: 2_500, net: 7_500 },
  columns: {
    table: "caisse",
    order: Object.keys(LABELS),
    hidden: ["source"],
    required: ["counterpart"],
    default: true,
    labels: LABELS,
  },
  rows: [
    row(1),
    row(2, {
      amount_cents: 10_000,
      direction: "in",
      counterpart: "Vente au comptoir",
      memo: null,
    }),
    row(3, {
      date: "2025-12-20",
      fiscal_locked: true,
      deletable: false,
      edit_fields: ["memo"],
      reconciled_document: {
        type: "Expense",
        id: 41,
        name: "Facture papeterie",
        url: "/app/administration/expenses?record=41",
      },
      frozen: "reconciled",
    }),
  ],
  cap: 5000,
  truncated: false,
  closings: [{ from: "2025-01-01", until: "2025-12-31", label: "2025" }],
  categories: ["Fournitures", "Ventes"],
  ledger_url: "/app/administration/transactions?cash_account_id=7",
};

type Call = { url: string; method: string; body?: string };

function stub({
  grants = ["administratio"],
  cash_register: cashRegister = CASH_REGISTER,
  refusal,
}: {
  grants?: string[];
  cash_register?: CashRegister;
  refusal?: {
    code: string;
    messages?: string[];
    fields?: Record<string, string[]>;
  };
} = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/administration/columns/")) return ok({ columns: cashRegister.columns });
      if (url.includes("/administratio/transactions") && method !== "GET") {
        if (refusal) return ok({ error: refusal }, 422);
        if (method === "DELETE") return Promise.resolve(new Response(null, { status: 204 }));
        return ok({ transaction: cashRegister.rows[0] }, method === "POST" ? 201 : 200);
      }
      if (url.includes("/my/administration/cash")) return ok({ administration_cash_register: cashRegister });
      return ok({});
    }),
  );
  return calls;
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

const headers = () =>
  within(screen.getByTestId("tableau"))
    .getAllByRole("columnheader")
    .map((h) => h.textContent);
const writings = (calls: Call[]) => calls.filter((a) => a.method !== "GET");

describe("Administratif, Caisse", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la carte de solde, les mouvements de l'exercice en entrée et sortie, leurs totaux", async () => {
    const calls = stub();
    renderPage("/administration/cash?structure_id=1");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Caisse" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.endsWith("/my/administration/cash?structure_id=1"))).toBe(true);
    const balance = screen.getByTestId("solde");
    expect(balance.textContent).toMatch(/87,50\s?€/);
    expect(balance.textContent).toMatch(/200,00\s?€/);
    expect(balance.textContent).toMatch(/112,50\s?€/);
    expect(within(balance).queryByText(/négatif/)).toBeNull();
    expect(headers()).toEqual(["Date", "Tiers", "Libellé", "Catégorie", "Entrée", "Sortie", "Rapprochement"]);
    const footer = screen.getByTestId("pied");
    expect(footer).toHaveTextContent("Total · 3 mouvements");
    expect(footer.textContent).toMatch(/100,00\s?€/);
    expect(footer.textContent).toMatch(/25,00\s?€/);
    const [, , former] = screen.getAllByTestId("rangee");
    // Une dépense rapprochée s'ouvre dans le tiroir des Dépenses v2.
    expect(
      within(former!).getByRole("link", {
        name: "Rapproché · Facture papeterie",
      }),
    ).toHaveAttribute("href", "/administration/expenses?record=41");
    expect(screen.getByRole("link", { name: "Voir dans le grand livre" })).toHaveAttribute("href", "/administration/transactions?cash_account_id=7");
    // La structure est requise : pas de « Toutes les structures ».
    expect(screen.queryByRole("option", { name: /Toutes/ })).toBeNull();
  });

  it("un solde négatif est signalé, comme la v1", async () => {
    stub({
      cash_register: {
        ...CASH_REGISTER,
        balance: { cents: -500, entries: 0, exits: 500, negatif: true },
      },
    });
    renderPage("/administration/cash");
    const balance = await screen.findByTestId("solde");
    expect(within(balance).getByText(/Le solde de la caisse est négatif/)).toBeInTheDocument();
  });

  it("la saisie : un montant illisible est signalé avant l'envoi ; « 1 234,56 » part tel quel, et c'est annoncé", async () => {
    const calls = stub();
    renderPage("/administration/cash");
    const input = await screen.findByTestId("saisie");
    const amount = within(input).getByRole("textbox", {
      name: "Montant (€)",
    });
    fireEvent.change(amount, { target: { value: "12,345" } });
    fireEvent.click(within(input).getByRole("button", { name: "Ajouter le mouvement" }));
    expect(amount).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(amount);
    expect(amount).toHaveAccessibleDescription(/deux décimales au plus/);
    // Le focus ne bouge pas (il était déjà là) : le refus se dit par la région vivante,
    // et se redit au refus suivant, même message.
    const live = within(input).getByTestId("annonce-refus");
    expect(live).toHaveAttribute("aria-live", "assertive");
    expect(live.textContent).toMatch(/deux décimales au plus/);
    const first = live.textContent;
    fireEvent.click(within(input).getByRole("button", { name: "Ajouter le mouvement" }));
    expect(live.textContent).toMatch(/deux décimales au plus/);
    expect(live.textContent).not.toBe(first);
    expect(writings(calls)).toHaveLength(0);

    fireEvent.change(amount, { target: { value: "1 234,56" } });
    fireEvent.change(within(input).getByLabelText("Date"), {
      target: { value: "2026-03-02" },
    });
    fireEvent.change(within(input).getByRole("combobox", { name: "Sens" }), {
      target: { value: "in" },
    });
    fireEvent.change(within(input).getByRole("textbox", { name: "Tiers" }), {
      target: { value: "Marché Exemple" },
    });
    fireEvent.click(within(input).getByRole("button", { name: "Ajouter le mouvement" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({
      url: "/api/v1/administratio/transactions",
      method: "POST",
    });
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({
      cash_account_id: 7,
      direction: "in",
      amount_euros: "1 234,56",
      date: "2026-03-02",
      counterpart: "Marché Exemple",
      memo: "",
      category: "",
    });
    await waitFor(() => expect(screen.getByTestId("annonce").textContent).toMatch(/Mouvement enregistré : entrée de 1[\s ]?234,56\s?€ le 02\/03\/2026\./));
    expect(amount).toHaveValue("");
    expect(document.activeElement).toBe(amount);
  });

  it("le verrou d'exercice : une date dans un exercice clôturé est refusée avant l'envoi", async () => {
    const calls = stub();
    renderPage("/administration/cash");
    const input = await screen.findByTestId("saisie");
    fireEvent.change(within(input).getByRole("textbox", { name: "Montant (€)" }), { target: { value: "5" } });
    const date = within(input).getByLabelText("Date");
    fireEvent.change(date, { target: { value: "2025-06-01" } });
    fireEvent.click(within(input).getByRole("button", { name: "Ajouter le mouvement" }));
    expect(date).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(document.activeElement).toBe(date));
    expect(date).toHaveAccessibleDescription(/L'exercice 2025 est clôturé/);
    expect(within(input).getByTestId("annonce-refus").textContent).toMatch(/L'exercice 2025 est clôturé/);
    expect(writings(calls)).toHaveLength(0);
  });

  it("un refus du serveur sur la saisie se dit à côté du champ en cause", async () => {
    stub({
      refusal: { code: "fiscal_year_closed", messages: ["Exercice clôturé"] },
    });
    renderPage("/administration/cash");
    const input = await screen.findByTestId("saisie");
    fireEvent.change(within(input).getByRole("textbox", { name: "Montant (€)" }), { target: { value: "5" } });
    fireEvent.click(within(input).getByRole("button", { name: "Ajouter le mouvement" }));
    const date = within(input).getByLabelText("Date");
    await waitFor(() => expect(document.activeElement).toBe(date));
    expect(date).toHaveAttribute("aria-invalid", "true");
    expect(date).toHaveAccessibleDescription(/Cet exercice est clôturé/);
    expect(within(input).getByTestId("annonce-refus").textContent).toMatch(/Cet exercice est clôturé/);
  });

  it("une cellule Sortie se corrige sur place ; une ligne d'un exercice clôturé ne propose que son libellé", async () => {
    const calls = stub();
    renderPage("/administration/cash");
    await screen.findByTestId("tableau");
    const [first, , former] = screen.getAllByTestId("rangee");
    fireEvent.click(within(first!).getByRole("button", { name: /modifier sortie/ }));
    const panel = screen.getByRole("group", { name: "Modifier sortie" });
    fireEvent.change(within(panel).getByRole("textbox"), {
      target: { value: "13,75" },
    });
    fireEvent.submit(panel);
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]!.url).toContain("/administratio/transactions/1/field");
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({
      field: "debit",
      value: "13,75",
    });
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (sortie) pour le mouvement du 10/03/2026."));

    expect(within(former!).queryByRole("button", { name: /modifier sortie/ })).toBeNull();
    expect(within(former!).queryByRole("button", { name: /modifier date/ })).toBeNull();
    expect(within(former!).getByRole("button", { name: /modifier libellé/ })).toBeInTheDocument();
  });

  it("le tiroir d'un mouvement verrouillé : il le dit, ne propose ni la suppression ni le montant", async () => {
    stub();
    renderPage("/administration/cash?transaction=3");
    const f = await screen.findByTestId("fiche-mouvement");
    expect(screen.getByRole("dialog", { name: "Tiers 3" })).toBeInTheDocument();
    expect(within(f).getByText(/exercice clôturé : seul son libellé se modifie encore/)).toBeInTheDocument();
    expect(within(f).queryByRole("button", { name: "Supprimer" })).toBeNull();
    fireEvent.click(within(f).getByRole("button", { name: "Modifier" }));
    const form = within(f).getByRole("form", { name: "Modifier le mouvement" });
    expect(within(form).getByRole("textbox", { name: "Montant (€)" })).toBeDisabled();
    expect(within(form).getByLabelText("Date")).toBeDisabled();
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("textbox", { name: "Libellé" })));
  });

  it("modifier : seuls les champs changés partent ; un montant garde son sens", async () => {
    const calls = stub();
    renderPage("/administration/cash?transaction=1");
    const f = await screen.findByTestId("fiche-mouvement");
    fireEvent.click(within(f).getByRole("button", { name: "Modifier" }));
    const form = within(f).getByRole("form", { name: "Modifier le mouvement" });
    fireEvent.change(within(form).getByRole("textbox", { name: "Montant (€)" }), { target: { value: "12,60" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Libellé" }), {
      target: { value: "Timbres et enveloppes" },
    });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({
      url: "/api/v1/administratio/transactions/1",
      method: "PATCH",
    });
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({
      amount_euros: "12,60",
      direction: "out",
      memo: "Timbres et enveloppes",
    });
    await waitFor(() => expect(document.activeElement).toBe(within(f).getByRole("heading", { level: 2 })));
  });

  it("supprimer : le motif est exigé, puis le focus va à la rangée voisine et c'est annoncé", async () => {
    const calls = stub();
    renderPage("/administration/cash?transaction=1");
    const f = await screen.findByTestId("fiche-mouvement");
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    const form = within(f).getByRole("form", {
      name: "Supprimer le mouvement",
    });
    const reason = within(form).getByRole("textbox", {
      name: /Motif de la suppression/,
    });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    expect(reason).toHaveAttribute("aria-invalid", "true");
    expect(writings(calls)).toHaveLength(0);
    fireEvent.change(reason, { target: { value: "Saisie en double" } });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(writings(calls)).toHaveLength(1));
    expect(writings(calls)[0]).toMatchObject({
      url: "/api/v1/administratio/transactions/1",
      method: "DELETE",
    });
    expect(JSON.parse(writings(calls)[0]!.body!)).toEqual({
      reason: "Saisie en double",
    });
    await waitFor(() => expect(screen.queryByRole("dialog")).toBeNull());
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement du 10/03/2026 supprimé.");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Vente au comptoir" })));
  });

  it("le focus ne tombe jamais sur la page : Annuler le rend au bouton du geste, un refus à l'alerte", async () => {
    stub({
      refusal: {
        code: "undeletable",
        messages: ["Ce mouvement ne se supprime pas."],
      },
    });
    renderPage("/administration/cash?transaction=1");
    const f = await screen.findByTestId("fiche-mouvement");
    const edit = within(f).getByRole("button", { name: "Modifier" });
    fireEvent.click(edit);
    fireEvent.click(within(f).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(edit));
    fireEvent.click(within(f).getByRole("button", { name: "Supprimer" }));
    const form = within(f).getByRole("form", {
      name: "Supprimer le mouvement",
    });
    fireEvent.change(within(form).getByRole("textbox"), {
      target: { value: "Erreur" },
    });
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer définitivement" }));
    const alert = await within(form).findByRole("alert");
    expect(alert).toHaveTextContent("Ce mouvement ne se supprime pas.");
    await waitFor(() => expect(document.activeElement).toBe(alert));
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/cash");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });
});
