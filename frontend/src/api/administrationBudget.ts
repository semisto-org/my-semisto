import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Option } from "./administration";

// Le budget annuel d'une structure (GET /my/administration/budget), réservé à
// la lentille `administratio` ; l'approbation aux admins du hub. Les types
// suivent les entrées OpenAPI des mêmes routes.

export type Direction = "revenue" | "expense";

export type BudgetRow = {
  key: string;
  row_id: number | null;
  direction: Direction;
  pole: Option | null;
  pole_label: string;
  category: string | null;
  category_label: string;
  outside_budget: boolean;
  budget_cents: number;
  actual_cents: number;
  gap_cents: number;
  unfavourable: boolean;
  percent: number | null;
  budgeter_cents: number | null;
  removal_confirmation: string | null;
};

export type SectionBudget = {
  key: Direction;
  label: string;
  rows: BudgetRow[];
  total: { budget_cents: number; actual_cents: number; gap_cents: number };
};

export type Budget = {
  id: number;
  status: { key: "draft" | "approved"; label: string };
  banner: { title: string; effect: string | null };
  elapsed_percent: number;
  elapsed: string;
  indicators: { key: string; label: string; actual_cents: number; budget_cents: number }[];
  sections: SectionBudget[];
  notes: string;
  reconciliation_help: string;
  gestures: { rows: boolean; notes: boolean; prefill: boolean; approve: boolean; remove: boolean };
  confirmations: { prefill: string; remove: string };
  prefill: string;
  approval: {
    help: string;
    assembly: Option | null;
    assemblies: Option[];
    new_assembly: string;
    admins_only: string | null;
  };
  poles: Option[];
  categories: Record<Direction, string[]>;
};

export type BudgetView = {
  structure: { id: number; name: string };
  year: number;
  years: number[];
  admin: boolean;
  budget: Budget | null;
  empty: { title: string; help: string; prefill: string; page_blanche: string } | null;
};

export type BudgetScreen = Pick<AdministrationHome, "context" | "bar"> & BudgetView;

export type BudgetResult = { budget: BudgetView; message: string; row_id: number | null };

export function budgetQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year", "year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  // `year` : le nom v1 que portent les liens de l'échéancier.
  const year = params.get("year");
  if (year && !p.has("year")) p.set("year", year);
  const q = p.toString();
  return `/my/administration/budget${q ? `?${q}` : ""}`;
}

export const budgetKey = (path: string) => ["administratif", "budget", path] as const;

export function useBudget(params: URLSearchParams, active: boolean) {
  const path = budgetQuery(params);
  return useQuery<BudgetScreen>({
    queryKey: budgetKey(path),
    queryFn: ({ signal }) => api<{ administration_budget: BudgetScreen }>(path, { signal }).then((r) => r.administration_budget),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export const createBudget = (structureId: number, year: number, prefill: boolean) =>
  api<BudgetResult>("/my/administration/budget", { method: "POST", body: { structure_id: structureId, year: year, prefill: prefill } });
export const saveNotes = (id: number, notes: string) => api<BudgetResult>(`/my/administration/budget/${id}`, { method: "PATCH", body: { notes } });
export const approveBudget = (id: number, assemblyId: string) =>
  api<BudgetResult>(`/my/administration/budget/${id}/approval`, { method: "PATCH", body: { assembly_id: assemblyId } });
export const removeApproval = (id: number) => api<BudgetResult>(`/my/administration/budget/${id}/approval`, { method: "DELETE" });
export const addRow = (id: number, row: { direction: Direction; pole_id: string | null; category: string | null; amount: string }) =>
  api<BudgetResult>(`/my/administration/budget/${id}/lines`, { method: "POST", body: row });
export const editRow = (id: number, changes: { amount?: string }) =>
  api<BudgetResult>(`/my/administration/budget/lines/${id}`, { method: "PATCH", body: changes });
export const removeRow = (id: number) => api<BudgetResult>(`/my/administration/budget/lines/${id}`, { method: "DELETE" });
