import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TransactionRow } from "../../api/administration";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LABELS = {
  date: "Date", account: "Compte", counterpart: "Tiers", memo: "Libellé", category: "Catégorie", reconciliation: "Rapprochement", source: "Source",
  credit: "Entrée", debit: "Sortie",
};

const CASH_REGISTER = { id: 5, name: "Caisse", kind: "cash" };
const BANK = { id: 6, name: "Compte courant", kind: "bank" };

const row = (id: number, counterpart: string, extra: Partial<TransactionRow> = {}): TransactionRow => ({
  id, date: "2026-11-20", amount_cents: -1250, counterpart, memo: null, category: "Plants", status: "unmatched", source: "manual", cash_account_id: 5,
  reconciled_document_type: null, reconciled_document_id: null, direction: "out", source_kind: "manual", cash_account: CASH_REGISTER, reconciled_document: null,
  frozen: null, fiscal_locked: false, edit_fields: ["date", "cash_account_id", "counterpart", "memo", "category", "credit", "debit"], deletable: true,
  ...extra,
});

const ROWS = [
  row(1, "Pépinière Exemple"),
  row(2, "Ferme Exemple", {
    amount_cents: 48000, direction: "in", source: "coda", source_kind: "bank", cash_account_id: 6, cash_account: BANK, frozen: "bank",
    edit_fields: ["counterpart", "memo", "category"],
  }),
];

const LEDGER = {
  transactions: ROWS, accounts: [CASH_REGISTER, BANK], year: 2026, tab: null, counts_by_tab: { to_reconcile: 2, reconciled: 0, ignored: 0, cash: 1 }, count_all: 2,
  totals: { count: 2, credit_cents: 48000, debit_cents: 1250 }, category_labels: ["Plants", "Frais bancaires"], cap: 5000, capped: false,
};

const SHELL = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  colonnes: { table: "transactions", order: Object.keys(LABELS), hidden: ["source"], required: ["counterpart"], defaut: true, labels: LABELS },
};

const TRANSACTION: { id: number; exercice_cloture: string | null; journal: never[]; suppression: { possible: boolean; reason_required: boolean; refus: string | null } } = { id: 1, exercice_cloture: null, journal: [], suppression: { possible: true, reason_required: true, refus: null } };

type Call = { url: string; method: string; body?: string };
type Writing = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({
  grants = ["administratio"],
  ledger = LEDGER,
  ledgerAfter,
  mouvement: transaction = TRANSACTION,
  write: write,
}: { grants?: string[]; ledger?: typeof LEDGER; ledgerAfter?: typeof LEDGER; mouvement?: typeof TRANSACTION; write?: Writing } = {}) {
  const calls: Call[] = [];
  let written = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET" && !url.includes("/columns/")) written = true;
      const gl = written && ledgerAfter ? ledgerAfter : ledger;
      if (init?.method && init.method !== "GET" && write) {
        const r = write(url, init);
        if (r) return r;
      }
      const id = url.match(/\/administratio\/transactions\/(\d+)$/)?.[1];
      if (id) return ok({ transaction: gl.transactions.find((t) => t.id === Number(id)) });
      if (url.includes("/administratio/transactions?")) return ok(gl);
      if (/\/my\/administration\/transactions\/\d+/.test(url)) return ok({ mouvement: transaction });
      if (url.includes("/my/administration/transactions")) return ok({ administration_transactions: SHELL });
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

describe("Administratif, Mouvements", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : l'entrée et la sortie en deux colonnes, leurs totaux, l'exercice demandé au grand livre", async () => {
    const calls = stub();
    renderPage("/administration/transactions");
    const table = await screen.findByTestId("tableau");
    const headers = within(table)
      .getAllByRole("columnheader")
      .map((h) => h.textContent)
      .filter((t) => t !== "Ouvrir");
    expect(headers).toEqual(["Date", "Compte", "Tiers", "Libellé", "Catégorie", "Rapprochement", "Entrée", "Sortie"]);
    const [output, entry] = within(table).getAllByTestId("rangee");
    expect(within(output!).getByRole("button", { name: /12,50.*modifier sortie/ })).toBeInTheDocument();
    expect(within(entry!).getByText("480,00 €")).toBeInTheDocument();
    const footer = within(table).getAllByRole("rowgroup").at(-1)!;
    expect(footer).toHaveTextContent("480,00 €");
    expect(footer).toHaveTextContent("12,50 €");
    expect(screen.getByTestId("resume")).toHaveTextContent("2 mouvements · solde +467,50 €");
    const ledger = calls.find((a) => a.url.includes("/administratio/transactions?"))!;
    expect(new URL(ledger.url, "http://x").searchParams.get("year")).toBe("2026");
    expect(new URL(ledger.url, "http://x").searchParams.get("all")).toBe("true");
  });

  it("un mouvement venu de la banque garde sa date, son compte et son montant, et le dit ; le tiers se modifie", async () => {
    stub();
    renderPage("/administration/transactions");
    await screen.findByTestId("tableau");
    const bank = screen.getAllByTestId("rangee")[1]!;
    expect(within(bank).queryByRole("button", { name: /modifier entrée/ })).toBeNull();
    expect(within(bank).queryByRole("button", { name: /modifier date/ })).toBeNull();
    expect(within(bank).getAllByText(/venu de l'extrait bancaire/).length).toBeGreaterThan(0);
    expect(within(bank).getByRole("button", { name: "Modifier tiers" })).toBeInTheDocument();
  });

  it("les onglets de la v1 passent au grand livre ; le compte se filtre au bouton", async () => {
    const calls = stub();
    const router = renderPage("/administration/transactions?status=ignored");
    await screen.findByTestId("tableau");
    expect(calls.some((a) => a.url.includes("/administratio/transactions?") && a.url.includes("tab=ignored"))).toBe(true);
    const tabs = screen.getByRole("navigation", { name: /onglets|statut/i });
    expect(within(tabs).getByRole("link", { name: /À rapprocher/ })).toHaveTextContent("2");
    fireEvent.change(screen.getByRole("combobox", { name: "Compte" }), { target: { value: "6" } });
    expect(router.state.location.search).not.toContain("cash_account_id");
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("cash_account_id=6"));
  });

  it("une sortie se tape en texte avec ses milliers : rien ne part avant Entrée, le focus revient", async () => {
    const fields: unknown[] = [];
    stub({
      write: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        fields.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ transaction: { ...ROWS[0]!, amount_cents: -123450 } })));
      },
    });
    renderPage("/administration/transactions");
    await screen.findByTestId("tableau");
    const cell = within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier sortie/ });
    fireEvent.click(cell);
    const panel = screen.getByTestId("panneau-cellule");
    const field = within(panel).getByRole("textbox", { name: "Sortie" });
    expect(field).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(field, { target: { value: "1.234,50" } });
    expect(fields).toHaveLength(0);
    fireEvent.submit(panel);
    await waitFor(() => expect(fields).toEqual([{ field: "debit", value: "1.234,50" }]));
    await waitFor(() => expect(screen.queryByTestId("panneau-cellule")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier sortie/ })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (sortie) pour « Pépinière Exemple ».");
  });

  it("Nouveau mouvement : le montant en texte, la caisse d'office, puis sa fiche", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      write: (url, init) => {
        if (!/\/administratio\/transactions$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ transaction: { id: 1 } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/transactions");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouveau mouvement" }));
    const form = await screen.findByTestId("formulaire-mouvement");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Nouveau mouvement" })));
    expect(within(form).getByRole("combobox", { name: "Compte" })).toHaveValue("5");
    expect(within(form).queryByRole("spinbutton")).toBeNull();
    fireEvent.change(within(form).getByRole("combobox", { name: "Sens" }), { target: { value: "in" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "1.234,50" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Tiers" }), { target: { value: "Client Exemple" } });
    fireEvent.click(within(form).getByRole("button", { name: "Créer le mouvement" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]).toMatchObject({ cash_account_id: "5", direction: "in", amount_euros: "1.234,50", counterpart: "Client Exemple" });
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
    expect(await screen.findByTestId("fiche-mouvement")).toBeInTheDocument();
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Client Exemple » créé.");
  });

  it("la fiche : Écarter garde le focus sur le bouton qui devient « Remettre dans la file », et c'est dit", async () => {
    const actions: string[] = [];
    stub({
      // Le grand livre relu dit désormais « écarté ».
      ledgerAfter: { ...LEDGER, transactions: [{ ...ROWS[0]!, status: "ignored" }, ROWS[1]!] },
      write: (url, init) => {
        if (init.method !== "POST" || !/\/(ignore|restore)$/.test(url)) return undefined;
        actions.push(url.split("/").at(-1)!);
        return Promise.resolve(new Response(JSON.stringify({ transaction: { id: 1 } })));
      },
    });
    renderPage("/administration/transactions?record=1");
    const record = await screen.findByTestId("fiche-mouvement");
    const button = within(record).getByRole("button", { name: "Écarter" });
    button.focus();
    fireEvent.click(button);
    await waitFor(() => expect(actions).toEqual(["ignore"]));
    const restore = await within(record).findByRole("button", { name: "Remettre dans la file" });
    expect(document.activeElement).toBe(restore);
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement écarté : il quitte la file à rapprocher.");
  });

  it("dans un exercice clôturé, seul le libellé part", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      ledger: { ...LEDGER, transactions: [{ ...ROWS[0]!, fiscal_locked: true, edit_fields: ["memo"] }, ROWS[1]!] },
      mouvement: { ...TRANSACTION, exercice_cloture: "Exercice 2026", suppression: { possible: false, reason_required: true, refus: "exercice_cloture" } },
      write: (url, init) => {
        if (init.method !== "PATCH" || !/transactions\/1$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ transaction: { id: 1 } })));
      },
    });
    renderPage("/administration/transactions?record=1");
    const record = await screen.findByTestId("fiche-mouvement");
    expect(within(record).getByText(/seul le libellé se corrige encore/)).toBeInTheDocument();
    expect(within(record).getByRole("textbox", { name: "Montant, en euros" })).toBeDisabled();
    expect(within(record).getByRole("textbox", { name: "Tiers" })).toBeDisabled();
    expect(within(record).getByText("Ce mouvement est dans un exercice clôturé : il ne se supprime plus.")).toBeInTheDocument();
    fireEvent.change(within(record).getByRole("textbox", { name: "Libellé" }), { target: { value: "Correction" } });
    fireEvent.click(within(record).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sendings).toEqual([{ memo: "Correction" }]));
    // Dit une seule fois, par le statut du formulaire.
    await within(record).findByText("Mouvement enregistré.");
    expect(screen.getAllByText("Mouvement enregistré.")).toHaveLength(1);
  });

  it("« Réinitialiser les filtres » de la liste vide vide aussi le formulaire", async () => {
    stub({ ledger: { ...LEDGER, transactions: [], count_all: 0, totals: { count: 0, credit_cents: 0, debit_cents: 0 } } });
    const router = renderPage("/administration/transactions?q=zzz&cash_account_id=6");
    expect(await screen.findByRole("searchbox", { name: "Recherche" })).toHaveValue("zzz");
    const link = (await screen.findAllByRole("link", { name: "Réinitialiser les filtres" })).at(-1)!;
    fireEvent.click(link);
    await waitFor(() => expect(router.state.location.search).not.toContain("q=zzz"));
    await waitFor(() => expect(screen.getByRole("searchbox", { name: "Recherche" })).toHaveValue(""));
    expect(screen.getByRole("combobox", { name: "Compte" })).toHaveValue("");
  });

  it("Supprimer un mouvement saisi à la main : le motif part, le focus va à la rangée voisine", async () => {
    const deletions: string[] = [];
    stub({
      write: (url, init) => {
        if (init.method !== "DELETE" || !/transactions\/1$/.test(url)) return undefined;
        deletions.push(init.body as string);
        return Promise.resolve(new Response(null, { status: 204 }));
      },
    });
    renderPage("/administration/transactions?record=1");
    const record = await screen.findByTestId("fiche-mouvement");
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer le mouvement" }));
    const reason = within(record).getByRole("textbox", { name: /Motif de la suppression/ });
    await waitFor(() => expect(document.activeElement).toBe(reason));
    fireEvent.change(reason, { target: { value: "Doublon" } });
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(deletions).toEqual([JSON.stringify({ reason: "Doublon" })]));
    await waitFor(() => expect(screen.queryByTestId("fiche-mouvement")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Ferme Exemple »" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Mouvement « Pépinière Exemple » supprimé.");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/transactions");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/my/administration") || a.url.includes("/administratio/"))).toBe(false);
  });
});
