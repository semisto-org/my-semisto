import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { budgetQuery, type Budget, type BudgetScreen, type BudgetRow, type BudgetView } from "../../api/administrationBudget";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const FRAME = {
  context: { structures: [{ id: 1, name: "Semisto ASBL" }], structure: { id: 1, name: "Semisto ASBL" }, fiscal_year: 2026, fiscal_years: [{ year: 2026, closing: false }], admin: true },
  bar: { home: { key: "overview", label: "Accueil", url: "/app/administration" }, groups: [], settings: [] },
};

const row = (r: Partial<BudgetRow>): BudgetRow => ({
  key: "ligne-1", row_id: 1, direction: "revenue", pole: { key: "3", label: "Academy" }, pole_label: "Academy", category: "Formations",
  category_label: "Formations", outside_budget: false, budget_cents: 800000, actual_cents: 200000, gap_cents: -600000, unfavourable: true,
  percent: 25, budgeter_cents: null, removal_confirmation: "Retirer la ligne « Formations » (8 000,00 €) ? Son réalisé passera hors budget.", ...r,
});

const TRAININGS = row({});
const OUTSIDE = row({ key: "hors-expense-0", row_id: null, direction: "expense", category: "Réparations", category_label: "Réparations", outside_budget: true,
  budget_cents: 0, actual_cents: 30000, gap_cents: 30000, percent: null, budgeter_cents: 30000, removal_confirmation: null });
const REPAIRS = row({ key: "ligne-2", row_id: 2, direction: "expense", category: "Réparations", category_label: "Réparations", budget_cents: 30000,
  actual_cents: 30000, gap_cents: 0, unfavourable: false, percent: 100 });

const BUDGET: Budget = {
  id: 4,
  status: { key: "draft", label: "Brouillon" },
  banner: { title: "Brouillon : ajuste les montants, puis fais-le approuver par l'assemblée générale. Approuvé, il se fige.", effect: null },
  elapsed_percent: 92,
  elapsed: "92 % de l'année écoulée : le trait sur chaque barre marque où on « devrait » en être.",
  indicators: [
    { key: "revenues", label: "Recettes", actual_cents: 200000, budget_cents: 800000 },
    { key: "expenses", label: "Dépenses", actual_cents: 30000, budget_cents: 0 },
    { key: "result", label: "Résultat", actual_cents: 170000, budget_cents: 800000 },
  ],
  sections: [
    { key: "revenue", label: "Recettes", rows: [TRAININGS], total: { budget_cents: 800000, actual_cents: 200000, gap_cents: -600000 } },
    { key: "expense", label: "Dépenses", rows: [OUTSIDE], total: { budget_cents: 0, actual_cents: 30000, gap_cents: 30000 } },
  ],
  notes: "",
  reconciliation_help: "Le réalisé se range sur la ligne du même pôle et de la même catégorie.",
  gestures: { rows: true, notes: true, prefill: true, approve: true, remove: false },
  confirmations: { prefill: "Toutes les lignes du budget seront remplacées par le réalisé 2025. Continuer ?", remove: "Le budget redeviendra un brouillon modifiable. Continuer ?" },
  prefill: "Remplacer les lignes par le réalisé 2025",
  approval: { help: "L'assemblée générale vote le budget de l'année.", assembly: null, assemblies: [{ key: "5", label: "AG ordinaire" }],
    new_assembly: "/app/administration/assemblies?record=new", admins_only: null },
  poles: [{ key: "3", label: "Academy" }],
  categories: { revenue: ["Formations"], expense: ["Réparations"] },
};

const VIEW: BudgetView = { structure: { id: 1, name: "Semisto ASBL" }, year: 2026, years: [2027, 2026], admin: true, budget: BUDGET, empty: null };
const EMPTY: BudgetView = { ...VIEW, budget: null,
  empty: { title: "Pas encore de budget pour 2026.", help: "Le plus simple : partir du réalisé 2025.", prefill: "Pré-remplir avec le réalisé 2025", page_blanche: "Partir d'une page blanche" } };
const APPROVED: BudgetView = { ...VIEW, budget: { ...BUDGET, status: { key: "approved", label: "Approuvé" },
  banner: { title: "Approuvé par l'assemblée générale : AG ordinaire.", effect: "Ce budget est figé." },
  gestures: { rows: false, notes: false, prefill: false, approve: false, remove: true } } };

type Call = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], view = VIEW, gesture: action }: { grants?: string[]; view?: BudgetView; gesture?: (url: string, method: string, body: string) => Promise<Response> } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET") return action ? action(url, init.method, init.body as string) : ok({});
      if (url.includes("/my/administration/budget")) return ok({ administration_budget: { ...FRAME, ...view } satisfies BudgetScreen });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry = "/administration/budget?structure_id=1") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const answer = (budget: BudgetView, message: string, row_id: number | null = null) =>
  Promise.resolve(new Response(JSON.stringify({ budget, message, row_id: row_id }), { status: 200 }));
const refusal = (code: string, message: string) => Promise.resolve(new Response(JSON.stringify({ error: { code, messages: [message] } }), { status: 422 }));

describe("Administratif, budget", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la requête garde la structure, l'exercice et l'année", () => {
    expect(budgetQuery(new URLSearchParams("structure_id=2&fiscal_year=2025&year=2027&x=1"))).toBe("/my/administration/budget?structure_id=2&fiscal_year=2025&year=2027");
    // Le lien de l'échéancier porte `year` (le nom v1) : il devient l'année du budget.
    expect(budgetQuery(new URLSearchParams("structure_id=2&fiscal_year=2026&year=2027"))).toBe("/my/administration/budget?structure_id=2&fiscal_year=2026&year=2027");
  });

  it("le budget contre le réalisé : indicateurs, lignes, hors budget", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Budget 2026" })).toBeInTheDocument();
    expect(screen.getByTestId("indicateurs")).toHaveTextContent("Recettes");
    const revenues = screen.getByTestId("tableau-revenue");
    expect(within(revenues).getByRole("rowheader", { name: /Formations/ })).toBeInTheDocument();
    expect(within(revenues).getByLabelText("Budget de Formations, en euros")).toHaveValue("8000");
    const expenses = screen.getByTestId("tableau-expense");
    expect(within(expenses).getByText("hors budget")).toBeInTheDocument();
    expect(within(expenses).getByRole("button", { name: /Budgéter Réparations à/ })).toBeInTheDocument();
  });

  it("pas encore de budget : pré-remplir, puis le focus va à l'état du budget", async () => {
    const calls = stub({ view: EMPTY, gesture: () => answer(VIEW, "Budget pré-rempli avec le réalisé 2025.") });
    renderPage();
    const empty = await screen.findByTestId("vide");
    fireEvent.click(within(empty).getByRole("button", { name: "Pré-remplir avec le réalisé 2025" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget pré-rempli"));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administration/budget");
    expect(JSON.parse(post.body!)).toEqual({ structure_id: 1, year: 2026, prefill: true });
    await waitFocus("heading", { level: 2, name: "Brouillon" });
  });

  it("corriger un montant : il part en quittant le champ ; un refus est annoncé sans voler le focus", async () => {
    const calls = stub({ gesture: (_u, _m, body) => (JSON.parse(body).amount === "1.234" ? refusal("invalid_amount", "Ce montant ne se lit pas.") : answer(VIEW, "Montant enregistré.")) });
    renderPage();
    const field = await screen.findByLabelText("Budget de Formations, en euros");
    fireEvent.change(field, { target: { value: "1.234" } });
    fireEvent.blur(field);
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Ce montant ne se lit pas.");
    expect(alert).not.toHaveFocus();
    expect(field).toHaveAttribute("aria-invalid", "true");
    const patch = calls.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/my/administration/budget/lines/1");
    expect(JSON.parse(patch.body!)).toEqual({ amount: "1.234" });

    fireEvent.change(field, { target: { value: "9 000,50" } });
    fireEvent.submit(field.closest("form")!);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Montant enregistré."));
  });

  it("budgéter un hors budget : la ligne naît au réalisé, le focus va à son montant", async () => {
    const after: BudgetView = { ...VIEW, budget: { ...BUDGET, sections: [BUDGET.sections[0]!, { ...BUDGET.sections[1]!, rows: [REPAIRS] }] } };
    const calls = stub({ gesture: () => answer(after, "Ligne ajoutée.", 2) });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Budgéter Réparations à/ }));
    const field = await screen.findByLabelText("Budget de Réparations, en euros");
    await waitFor(() => expect(field).toHaveFocus());
    expect(JSON.parse(calls.find((a) => a.method === "POST")!.body!)).toEqual({ direction: "expense", pole_id: "3", category: "Réparations", amount: "300" });
  });

  it("retirer une ligne : une confirmation, puis le focus ne tombe pas", async () => {
    const after: BudgetView = { ...VIEW, budget: { ...BUDGET, sections: [{ ...BUDGET.sections[0]!, rows: [] }, BUDGET.sections[1]!] } };
    const calls = stub({ gesture: () => answer(after, "Ligne retirée.") });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Retirer la ligne Formations" }));
    const yes = screen.getByRole("button", { name: "Oui, retirer" });
    await waitFor(() => expect(yes).toHaveFocus());
    expect(yes).toHaveAccessibleDescription(TRAININGS.removal_confirmation!);
    fireEvent.click(yes);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Ligne retirée."));
    expect(calls.find((a) => a.method === "DELETE")!.url).toBe("/api/v1/my/administration/budget/lines/1");
    await waitFocus("heading", { level: 2, name: "Recettes" });
    expect(document.activeElement).not.toBe(document.body);
  });

  it("ajouter une ligne : le montant est exigé, puis il part avec le sens, le pôle et la catégorie", async () => {
    const calls = stub({ gesture: () => answer(VIEW, "Ligne ajoutée.", 9) });
    renderPage();
    const form = await screen.findByTestId("nouvelle-ligne");
    fireEvent.click(within(form).getByRole("radio", { name: "Recette" }));
    fireEvent.change(within(form).getByLabelText("Catégorie"), { target: { value: "Formations" } });
    const field = within(form).getByLabelText("Budget, en euros");
    for (const _ of [1, 2]) {
      within(form).getByRole("button", { name: "Ajouter la ligne" }).focus();
      fireEvent.click(within(form).getByRole("button", { name: "Ajouter la ligne" }));
      expect(await within(form).findByRole("alert")).toHaveTextContent("Indique le montant");
      await waitFor(() => expect(field).toHaveFocus());
      expect(field).toHaveAccessibleDescription("Indique le montant budgété, en euros.");
    }
    expect(calls.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(form).getByLabelText("Budget, en euros"), { target: { value: "1.234,50" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la ligne" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Ligne ajoutée."));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administration/budget/4/lines");
    expect(JSON.parse(post.body!)).toEqual({ direction: "revenue", pole_id: null, category: "Formations", amount: "1.234,50" });
  });

  it("approuver : l'AG se choisit, puis le budget figé n'offre plus de champ", async () => {
    const calls = stub({ gesture: () => answer(APPROVED, "Budget approuvé : il est figé.") });
    renderPage();
    const block = await screen.findByTestId("approbation");
    const button = within(block).getByRole("button", { name: "Approuvé par cette AG" });
    fireEvent.click(button);
    const first = await within(block).findByRole("alert");
    expect(first).toHaveTextContent("Choisis l'AG");
    await waitFor(() => expect(first).toHaveFocus());
    // Une seconde fois : le refus revient dans la page et reprend le focus.
    button.focus();
    fireEvent.click(button);
    await waitFor(() => expect(within(block).getByRole("alert")).toHaveFocus());
    expect(within(block).getByRole("alert")).not.toBe(first);
    const choice = within(block).getByRole("combobox", { name: "L'AG qui l'a approuvé" });
    expect(choice).toHaveAttribute("aria-invalid", "true");
    fireEvent.focus(choice);
    fireEvent.change(choice, { target: { value: "ordinaire" } });
    fireEvent.click(await within(block).findByRole("option", { name: "AG ordinaire" }));
    expect(within(block).queryByRole("alert")).not.toBeInTheDocument();
    expect(choice).not.toHaveAttribute("aria-invalid", "true");
    fireEvent.click(within(block).getByRole("button", { name: "Approuvé par cette AG" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget approuvé"));
    expect(JSON.parse(calls.find((a) => a.method === "PATCH")!.body!)).toEqual({ assembly_id: "5" });
    await waitFocus("heading", { level: 2, name: "Approuvé" });
    expect(screen.queryByLabelText("Budget de Formations, en euros")).not.toBeInTheDocument();
    expect(screen.queryByTestId("nouvelle-ligne")).not.toBeInTheDocument();
    expect(screen.getByLabelText("Notes du budget")).toHaveAttribute("readonly");
  });

  it("retirer l'approbation demande une confirmation ; Annuler rend le focus", async () => {
    const calls = stub({ view: APPROVED, gesture: () => answer(VIEW, "Approbation retirée : le budget est de nouveau un brouillon.") });
    renderPage();
    const block = await screen.findByTestId("approbation");
    fireEvent.click(within(block).getByRole("button", { name: "Retirer l'approbation" }));
    await waitFor(() => expect(within(block).getByRole("button", { name: "Oui, retirer l'approbation" })).toHaveFocus());
    fireEvent.click(within(block).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(block).getByRole("button", { name: "Retirer l'approbation" })).toHaveFocus());
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(within(block).getByRole("button", { name: "Retirer l'approbation" }));
    fireEvent.click(within(block).getByRole("button", { name: "Oui, retirer l'approbation" }));
    await waitFocus("heading", { level: 2, name: "Brouillon" });
    expect(calls.find((a) => a.method === "DELETE")!.url).toBe("/api/v1/my/administration/budget/4/approval");
  });

  it("remplacer les lignes par le réalisé demande une confirmation", async () => {
    const calls = stub({ gesture: () => answer(VIEW, "Budget pré-rempli avec le réalisé 2025.") });
    renderPage();
    const block = await screen.findByTestId("notes");
    fireEvent.click(within(block).getByRole("button", { name: "Remplacer les lignes par le réalisé 2025" }));
    const yes = within(block).getByRole("button", { name: "Oui, remplacer les lignes" });
    expect(yes).toHaveAccessibleDescription(BUDGET.confirmations.prefill);
    fireEvent.click(yes);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget pré-rempli"));
    expect(JSON.parse(calls.find((a) => a.method === "POST")!.body!)).toEqual({ structure_id: 1, year: 2026, prefill: true });
  });

  it("sans la lentille : accès réservé, aucune requête du budget", async () => {
    const calls = stub({ grants: [] });
    renderPage();
    expect((await screen.findAllByText(/réservé/i)).length).toBeGreaterThan(0);
    expect(calls.some((a) => a.url.includes("/my/administration/budget"))).toBe(false);
  });
});
