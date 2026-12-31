import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { BudgetRow, BudgetScenario, SessionBudget } from "../../api/academyBudget";
import { makeQueryClient, routes } from "../../app/App";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
  },
};

const tab = (key: string, label: string) => ({ key: key, label: label, url: `/app/academy/sessions/4/${key}`, account: null, balance_cents: null });
const line = { id: "aaaa1111", label: "Animation", per: "session" as const, quantity: "2", unit_cents: 48000, category: null, supplier: "Ada Exemple", supplier_contact_id: null, due_on: "2027-03-13" };
const ROWS: BudgetRow[] = [
  { key: "line-aaaa1111", kind: "line", label: "Animation", detail: "2 jours × 480 €", planned_cents: 96000, real_cents: 0, remaining_cents: 96000, state: "upcoming", due_on: "2027-03-13", line },
  { key: "expense-3", kind: "expense", label: "Impression", detail: "Arrivée sans avoir été prévue", planned_cents: 0, real_cents: 4200, remaining_cents: 0, state: "unplanned", due_on: null, line: null },
];
const scenario = (key: BudgetScenario["key"], count: number, revenue: number): BudgetScenario => ({
  key, count, revenue_cents: revenue, revenue_detail: `${count} places à 340 € TVAC`, planned_cents: 96000, real_cents: 4200, remaining_cents: 96000,
  final_cents: 100200, result_cents: revenue - 100200, rows: ROWS,
});
const BUDGET: SessionBudget = {
  id: 4,
  project_id: 11,
  header: {
    session: { project_id: 11, name: "Concevoir sa forêt comestible", track: { key: "open", label: "Inscriptions ouvertes" }, type: null, from: "2027-01-09", until: "2027-01-10", location: null, facilitators: [], canceled: false, day_of: null },
    tabs: [tab("budget", "Budget"), tab("finances", "Bilan")],
    settings: null,
  },
  writable: true,
  scenarios: [scenario("current", 10, 281000), scenario("target", 18, 505800)],
  default_scenario: "current",
  real_expenses_count: 1,
  unit_price_incl_vat_cents: 34000,
  break_even_count: 6,
  categories: ["Plants"],
  search_suppliers: false,
  price_url: "/app/academy/sessions/4/pricing",
};

function open(budget: SessionBudget = BUDGET, answer: [unknown, number] = [{ budget_line: line }, 201]) {
  const writes: { url: string; method: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(status === 204 ? null : JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      const summary = answerEmptyTableOfContents(url);
      if (summary) return summary;
      if (init?.method && init.method !== "GET") {
        writes.push({ url: url.replace(/^\/api\/v1/, ""), method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return ok(...answer);
      }
      return url.endsWith("/my/academy/sessions/4/budget") ? ok({ academy_session_budget: budget }) : ok({});
    }),
  );
  const router = createMemoryRouter(routes, { initialEntries: ["/academy/sessions/4/budget"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return writes;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("the Budget tab", () => {
  it("shows where the session lands, today and at the target", async () => {
    open();
    const figures = await screen.findByTestId("budget-figures");
    expect(figures).toHaveTextContent(/Résultat prévu\s*1\s808\s€\s*Coûts couverts dès 6 inscrit·es/);
    expect(figures).toHaveTextContent("1 dépense dans l'Administratif");
    const rows = screen.getAllByTestId("budget-row");
    expect(rows[0]).toHaveTextContent(/À venir · 13 mars/);
    expect(rows[1]).toHaveTextContent("Pas prévue");
    expect(within(rows[1]!).queryByRole("button")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "18 visé·es" }));
    expect(figures).toHaveTextContent(/4\s056\s€/);
  });

  it("plans a cost: its effect shows before saving, amounts travel with a point", async () => {
    const writes = open();
    fireEvent.click(await screen.findByTestId("budget-add"));
    const form = screen.getByTestId("budget-line-form");
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    expect(within(form).getByText("Indique de quoi il s'agit.")).toBeInTheDocument();
    expect(writes).toHaveLength(0);
    fireEvent.change(within(form).getByLabelText("Quoi ?"), { target: { value: "Plants" } });
    fireEvent.change(within(form).getByLabelText("Montant hors TVA (€)"), { target: { value: "150,50" } });
    expect(within(form).getByTestId("budget-line-effect")).toHaveTextContent(/1\s808\s€ avant, 1\s657,50\s€ avec cette dépense/);
    fireEvent.click(within(form).getByLabelText("Par participant·e"));
    expect(within(form).getByTestId("budget-line-effect")).toHaveTextContent(/303\s€ avec cette dépense/);
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(screen.queryByTestId("budget-line-form")).not.toBeInTheDocument());
    expect(writes).toEqual([{ url: "/projects/11/budget_lines", method: "POST", body: { label: "Plants", per: "participant", quantity: "1", unit_euros: "150.50", category: "", supplier: "", due_on: "" } }]);
    expect(screen.getByTestId("budget-said")).toHaveTextContent("Plants : dépense prévue ajoutée.");
  });

  it("corrects, then removes a planned cost after a confirmation", async () => {
    const writes = open(BUDGET, [null, 204]);
    fireEvent.click(within((await screen.findAllByTestId("budget-row"))[0]!).getByRole("button", { name: "Modifier Animation" }));
    const form = screen.getByTestId("budget-line-form");
    expect(within(form).getByLabelText("Montant hors TVA (€)")).toHaveValue("480");
    expect(within(form).getByTestId("budget-line-effect")).toHaveTextContent("sans changement");
    fireEvent.change(within(form).getByLabelText("Montant hors TVA (€)"), { target: { value: "500" } });
    expect(within(form).getByTestId("budget-line-effect")).toHaveTextContent(/1\s768\s€ avec ce changement/);
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer" }));
    expect(writes).toHaveLength(0);
    fireEvent.click(within(within(form).getByRole("group", { name: "Supprimer" })).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(writes).toEqual([{ url: "/projects/11/budget_lines/aaaa1111", method: "DELETE", body: null }]));
  });

  it("only reads for someone who cannot write in the session", async () => {
    open({ ...BUDGET, writable: false, price_url: null });
    await screen.findByTestId("budget-figures");
    expect(screen.queryByTestId("budget-add")).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Modifier Animation" })).not.toBeInTheDocument();
    expect(screen.queryByText("Voir le calcul du prix")).not.toBeInTheDocument();
  });
});
