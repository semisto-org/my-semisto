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
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: { id: 1, nom: "Semisto ASBL" }, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
};

const row = (r: Partial<BudgetRow>): BudgetRow => ({
  cle: "ligne-1", ligne_id: 1, sens: "revenue", pole: { cle: "3", libelle: "Academy" }, pole_libelle: "Academy", categorie: "Formations",
  categorie_libelle: "Formations", hors_budget: false, budget_cents: 800000, realise_cents: 200000, ecart_cents: -600000, defavorable: true,
  pourcent: 25, budgeter_cents: null, confirmation_retrait: "Retirer la ligne « Formations » (8 000,00 €) ? Son réalisé passera hors budget.", ...r,
});

const TRAININGS = row({});
const OUTSIDE = row({ cle: "hors-expense-0", ligne_id: null, sens: "expense", categorie: "Réparations", categorie_libelle: "Réparations", hors_budget: true,
  budget_cents: 0, realise_cents: 30000, ecart_cents: 30000, pourcent: null, budgeter_cents: 30000, confirmation_retrait: null });
const REPAIRS = row({ cle: "ligne-2", ligne_id: 2, sens: "expense", categorie: "Réparations", categorie_libelle: "Réparations", budget_cents: 30000,
  realise_cents: 30000, ecart_cents: 0, defavorable: false, pourcent: 100 });

const BUDGET: Budget = {
  id: 4,
  statut: { cle: "draft", libelle: "Brouillon" },
  bandeau: { titre: "Brouillon : ajuste les montants, puis fais-le approuver par l'assemblée générale. Approuvé, il se fige.", effet: null },
  ecoule_pourcent: 92,
  ecoule: "92 % de l'année écoulée : le trait sur chaque barre marque où on « devrait » en être.",
  indicateurs: [
    { cle: "revenues", libelle: "Recettes", realise_cents: 200000, budget_cents: 800000 },
    { cle: "expenses", libelle: "Dépenses", realise_cents: 30000, budget_cents: 0 },
    { cle: "result", libelle: "Résultat", realise_cents: 170000, budget_cents: 800000 },
  ],
  sections: [
    { cle: "revenue", libelle: "Recettes", lignes: [TRAININGS], total: { budget_cents: 800000, realise_cents: 200000, ecart_cents: -600000 } },
    { cle: "expense", libelle: "Dépenses", lignes: [OUTSIDE], total: { budget_cents: 0, realise_cents: 30000, ecart_cents: 30000 } },
  ],
  notes: "",
  aide_rapprochement: "Le réalisé se range sur la ligne du même pôle et de la même catégorie.",
  gestes: { lignes: true, notes: true, preremplir: true, approuver: true, retirer: false },
  confirmations: { preremplir: "Toutes les lignes du budget seront remplacées par le réalisé 2025. Continuer ?", retirer: "Le budget redeviendra un brouillon modifiable. Continuer ?" },
  preremplir: "Remplacer les lignes par le réalisé 2025",
  approbation: { aide: "L'assemblée générale vote le budget de l'année.", assemblee: null, assemblees: [{ cle: "5", libelle: "AG ordinaire" }],
    nouvelle_assemblee: "/app/administration/assemblies?record=new", admins_seulement: null },
  poles: [{ cle: "3", libelle: "Academy" }],
  categories: { revenue: ["Formations"], expense: ["Réparations"] },
};

const VIEW: BudgetView = { structure: { id: 1, nom: "Semisto ASBL" }, annee: 2026, annees: [2027, 2026], admin: true, budget: BUDGET, vide: null };
const EMPTY: BudgetView = { ...VIEW, budget: null,
  vide: { titre: "Pas encore de budget pour 2026.", aide: "Le plus simple : partir du réalisé 2025.", preremplir: "Pré-remplir avec le réalisé 2025", page_blanche: "Partir d'une page blanche" } };
const APPROVED: BudgetView = { ...VIEW, budget: { ...BUDGET, statut: { cle: "approved", libelle: "Approuvé" },
  bandeau: { titre: "Approuvé par l'assemblée générale : AG ordinaire.", effet: "Ce budget est figé." },
  gestes: { lignes: false, notes: false, preremplir: false, approuver: false, retirer: true } } };

type Call = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], vue: view = VIEW, geste: action }: { grants?: string[]; vue?: BudgetView; geste?: (url: string, method: string, body: string) => Promise<Response> } = {}) {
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
      if (url.includes("/my/administration/budget")) return ok({ administratif_budget: { ...FRAME, ...view } satisfies BudgetScreen });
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
  Promise.resolve(new Response(JSON.stringify({ budget, message, ligne_id: row_id }), { status: 200 }));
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
    const calls = stub({ vue: EMPTY, geste: () => answer(VIEW, "Budget pré-rempli avec le réalisé 2025.") });
    renderPage();
    const empty = await screen.findByTestId("vide");
    fireEvent.click(within(empty).getByRole("button", { name: "Pré-remplir avec le réalisé 2025" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget pré-rempli"));
    const post = calls.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administration/budget");
    expect(JSON.parse(post.body!)).toEqual({ structure_id: 1, year: 2026, preremplir: true });
    await waitFocus("heading", { level: 2, name: "Brouillon" });
  });

  it("corriger un montant : il part en quittant le champ ; un refus est annoncé sans voler le focus", async () => {
    const calls = stub({ geste: (_u, _m, body) => (JSON.parse(body).montant === "1.234" ? refusal("invalid_amount", "Ce montant ne se lit pas.") : answer(VIEW, "Montant enregistré.")) });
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
    expect(JSON.parse(patch.body!)).toEqual({ montant: "1.234" });

    fireEvent.change(field, { target: { value: "9 000,50" } });
    fireEvent.submit(field.closest("form")!);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Montant enregistré."));
  });

  it("budgéter un hors budget : la ligne naît au réalisé, le focus va à son montant", async () => {
    const after: BudgetView = { ...VIEW, budget: { ...BUDGET, sections: [BUDGET.sections[0]!, { ...BUDGET.sections[1]!, lignes: [REPAIRS] }] } };
    const calls = stub({ geste: () => answer(after, "Ligne ajoutée.", 2) });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Budgéter Réparations à/ }));
    const field = await screen.findByLabelText("Budget de Réparations, en euros");
    await waitFor(() => expect(field).toHaveFocus());
    expect(JSON.parse(calls.find((a) => a.method === "POST")!.body!)).toEqual({ sens: "expense", pole_id: "3", categorie: "Réparations", montant: "300" });
  });

  it("retirer une ligne : une confirmation, puis le focus ne tombe pas", async () => {
    const after: BudgetView = { ...VIEW, budget: { ...BUDGET, sections: [{ ...BUDGET.sections[0]!, lignes: [] }, BUDGET.sections[1]!] } };
    const calls = stub({ geste: () => answer(after, "Ligne retirée.") });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Retirer la ligne Formations" }));
    const yes = screen.getByRole("button", { name: "Oui, retirer" });
    await waitFor(() => expect(yes).toHaveFocus());
    expect(yes).toHaveAccessibleDescription(TRAININGS.confirmation_retrait!);
    fireEvent.click(yes);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Ligne retirée."));
    expect(calls.find((a) => a.method === "DELETE")!.url).toBe("/api/v1/my/administration/budget/lines/1");
    await waitFocus("heading", { level: 2, name: "Recettes" });
    expect(document.activeElement).not.toBe(document.body);
  });

  it("ajouter une ligne : le montant est exigé, puis il part avec le sens, le pôle et la catégorie", async () => {
    const calls = stub({ geste: () => answer(VIEW, "Ligne ajoutée.", 9) });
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
    expect(JSON.parse(post.body!)).toEqual({ sens: "revenue", pole_id: null, categorie: "Formations", montant: "1.234,50" });
  });

  it("approuver : l'AG se choisit, puis le budget figé n'offre plus de champ", async () => {
    const calls = stub({ geste: () => answer(APPROVED, "Budget approuvé : il est figé.") });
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
    expect(JSON.parse(calls.find((a) => a.method === "PATCH")!.body!)).toEqual({ assemblee_id: "5" });
    await waitFocus("heading", { level: 2, name: "Approuvé" });
    expect(screen.queryByLabelText("Budget de Formations, en euros")).not.toBeInTheDocument();
    expect(screen.queryByTestId("nouvelle-ligne")).not.toBeInTheDocument();
    expect(screen.getByLabelText("Notes du budget")).toHaveAttribute("readonly");
  });

  it("retirer l'approbation demande une confirmation ; Annuler rend le focus", async () => {
    const calls = stub({ vue: APPROVED, geste: () => answer(VIEW, "Approbation retirée : le budget est de nouveau un brouillon.") });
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
    const calls = stub({ geste: () => answer(VIEW, "Budget pré-rempli avec le réalisé 2025.") });
    renderPage();
    const block = await screen.findByTestId("notes");
    fireEvent.click(within(block).getByRole("button", { name: "Remplacer les lignes par le réalisé 2025" }));
    const yes = within(block).getByRole("button", { name: "Oui, remplacer les lignes" });
    expect(yes).toHaveAccessibleDescription(BUDGET.confirmations.preremplir);
    fireEvent.click(yes);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget pré-rempli"));
    expect(JSON.parse(calls.find((a) => a.method === "POST")!.body!)).toEqual({ structure_id: 1, year: 2026, preremplir: true });
  });

  it("sans la lentille : accès réservé, aucune requête du budget", async () => {
    const calls = stub({ grants: [] });
    renderPage();
    expect((await screen.findAllByText(/réservé/i)).length).toBeGreaterThan(0);
    expect(calls.some((a) => a.url.includes("/my/administration/budget"))).toBe(false);
  });
});
