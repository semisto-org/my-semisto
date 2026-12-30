import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// The « Budget » tab of an Academy session (GET /my/academy/sessions/:id/budget):
// what is planned, what is spent, where the session lands. Every figure is
// excluding VAT and computed by the server, for today's participants and for the
// target. Planned costs are the lines of the price calculator, written one by one
// through /projects/:id/budget_lines.

export type BudgetLine = {
  id: string;
  label: string;
  per: "session" | "participant";
  quantity: string;
  unit_cents: number;
  category: string | null;
  supplier: string | null;
  supplier_contact_id: number | null;
  due_on: string | null;
};

export type BudgetRow = {
  key: string;
  kind: "line" | "planned_expense" | "expense";
  label: string;
  detail: string | null;
  planned_cents: number;
  real_cents: number;
  remaining_cents: number;
  state: "upcoming" | "partial" | "done" | "unplanned";
  due_on: string | null;
  line: BudgetLine | null;
};

export type BudgetScenario = {
  key: "current" | "target";
  count: number;
  revenue_cents: number;
  revenue_detail: string;
  planned_cents: number;
  real_cents: number;
  remaining_cents: number;
  final_cents: number;
  result_cents: number;
  rows: BudgetRow[];
};

export type SessionBudget = {
  id: number;
  project_id: number;
  entete: ApiSessionHeader;
  writable: boolean;
  scenarios: BudgetScenario[];
  default_scenario: BudgetScenario["key"];
  real_expenses_count: number;
  unit_price_incl_vat_cents: number;
  break_even_count: number | null;
  categories: string[];
  search_suppliers: boolean;
  price_url: string | null;
};

export function useSessionBudget(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "session", String(id ?? ""), "budget"],
    queryFn: ({ signal }) => api<{ academy_session_budget: SessionBudget }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/budget`, { signal }).then((r) => r.academy_session_budget),
    enabled: Boolean(id),
  });
}

export type BudgetLineInput = {
  label: string;
  per: BudgetLine["per"];
  quantity: string;
  unit_euros: string;
  category: string;
  supplier: string;
  supplier_contact_id?: string;
  due_on: string;
};

export type BudgetLineChange = { action: "create"; input: BudgetLineInput } | { action: "update"; id: string; input: BudgetLineInput } | { action: "remove"; id: string };

// The price calculator reads the same lines: the whole Academy cache is refreshed.
export function useBudgetLineChange(projectId: number) {
  const client = useQueryClient();
  const base = `/projects/${projectId}/budget_lines`;
  return useMutation({
    mutationFn: (c: BudgetLineChange) => {
      if (c.action === "create") return api<unknown>(base, { method: "POST", body: c.input });
      if (c.action === "update") return api<unknown>(`${base}/${c.id}`, { method: "PATCH", body: c.input });
      return api<unknown>(`${base}/${c.id}`, { method: "DELETE" });
    },
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
