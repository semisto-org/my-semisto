import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Option } from "./administration";

// Le budget annuel d'une structure (GET /my/administration/budget), réservé à
// la lentille `administratio` ; l'approbation aux admins du hub. Les types
// suivent les entrées OpenAPI des mêmes routes.

export type Direction = "revenue" | "expense";

export type BudgetRow = {
  cle: string;
  ligne_id: number | null;
  sens: Direction;
  pole: Option | null;
  pole_libelle: string;
  categorie: string | null;
  categorie_libelle: string;
  hors_budget: boolean;
  budget_cents: number;
  realise_cents: number;
  ecart_cents: number;
  defavorable: boolean;
  pourcent: number | null;
  budgeter_cents: number | null;
  confirmation_retrait: string | null;
};

export type SectionBudget = {
  cle: Direction;
  libelle: string;
  lignes: BudgetRow[];
  total: { budget_cents: number; realise_cents: number; ecart_cents: number };
};

export type Budget = {
  id: number;
  statut: { cle: "draft" | "approved"; libelle: string };
  bandeau: { titre: string; effet: string | null };
  ecoule_pourcent: number;
  ecoule: string;
  indicateurs: { cle: string; libelle: string; realise_cents: number; budget_cents: number }[];
  sections: SectionBudget[];
  notes: string;
  aide_rapprochement: string;
  gestes: { lignes: boolean; notes: boolean; preremplir: boolean; approuver: boolean; retirer: boolean };
  confirmations: { preremplir: string; retirer: string };
  preremplir: string;
  approbation: {
    aide: string;
    assemblee: Option | null;
    assemblees: Option[];
    nouvelle_assemblee: string;
    admins_seulement: string | null;
  };
  poles: Option[];
  categories: Record<Direction, string[]>;
};

export type BudgetView = {
  structure: { id: number; nom: string };
  annee: number;
  annees: number[];
  admin: boolean;
  budget: Budget | null;
  vide: { titre: string; aide: string; preremplir: string; page_blanche: string } | null;
};

export type BudgetScreen = Pick<AdministrationHome, "contexte" | "barre"> & BudgetView;

export type BudgetResult = { budget: BudgetView; message: string; ligne_id: number | null };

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
    queryFn: ({ signal }) => api<{ administratif_budget: BudgetScreen }>(path, { signal }).then((r) => r.administratif_budget),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export const createBudget = (structureId: number, year: number, prefill: boolean) =>
  api<BudgetResult>("/my/administration/budget", { method: "POST", body: { structure_id: structureId, year: year, preremplir: prefill } });
export const saveNotes = (id: number, notes: string) => api<BudgetResult>(`/my/administration/budget/${id}`, { method: "PATCH", body: { notes } });
export const approveBudget = (id: number, assemblyId: string) =>
  api<BudgetResult>(`/my/administration/budget/${id}/approval`, { method: "PATCH", body: { assemblee_id: assemblyId } });
export const removeApproval = (id: number) => api<BudgetResult>(`/my/administration/budget/${id}/approval`, { method: "DELETE" });
export const addRow = (id: number, row: { sens: Direction; pole_id: string | null; categorie: string | null; montant: string }) =>
  api<BudgetResult>(`/my/administration/budget/${id}/lines`, { method: "POST", body: row });
export const editRow = (id: number, changements: { montant?: string }) =>
  api<BudgetResult>(`/my/administration/budget/lines/${id}`, { method: "PATCH", body: changements });
export const removeRow = (id: number) => api<BudgetResult>(`/my/administration/budget/lines/${id}`, { method: "DELETE" });
