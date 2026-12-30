import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Ratio } from "../ui/RatioHeures";
import type { TravailAssigne } from "./personTasks";

// Les rapports du hub (v1 `/reports/*`, ISC-39) : lecture seule, vus avec MES
// droits (`Recording.visible_to`), dans le hub courant.

export type Echeances = { horizon_days: number; items: TravailAssigne[] };
export type EnRetard = { buckets: Record<"today" | "this_week" | "last_week" | "older", TravailAssigne[]>; total: number };
export type NonAssignes = { items: TravailAssigne[] };

export type LigneFinances = { label: string; revenues_cents: number; expenses_cents: number; balance_cents: number };
export type Finances = {
  year: number;
  years: number[];
  total_revenues_cents: number;
  total_expenses_cents: number;
  balance_cents: number;
  unallocated_expenses_cents: number;
  by_pole: LigneFinances[];
  by_project: LigneFinances[];
};

export type LigneTimesheets = {
  id: number;
  label: string;
  hours: number;
  within_package_hours: number;
  beyond_package_hours: number;
  volunteer_hours: number;
};
export type RapportTimesheets = {
  from: string;
  to: string;
  person_id: number | null;
  project_id: number | null;
  people: { id: number; display_name: string }[];
  projects: { id: number; name: string }[];
  ratio: Ratio;
  by_person: LigneTimesheets[];
  by_project: LigneTimesheets[];
};

const lire = <T,>(chemin: string) => ({ queryFn: ({ signal }: { signal: AbortSignal }) => api<T>(chemin, { signal }) });

export const useAVenir = (jours: number) =>
  useQuery<Echeances>({ queryKey: ["rapports", "upcoming", jours], placeholderData: keepPreviousData, ...lire<Echeances>(`/reports/upcoming?within_days=${jours}`) });
export const useEnRetard = () => useQuery<EnRetard>({ queryKey: ["rapports", "overdue"], ...lire<EnRetard>("/reports/overdue") });
export const useNonAssignes = () => useQuery<NonAssignes>({ queryKey: ["rapports", "unassigned"], ...lire<NonAssignes>("/reports/unassigned") });
export function useRapportTimesheets(filtres: { from?: string; to?: string; person_id?: string; project_id?: string }) {
  const q = new URLSearchParams(Object.entries(filtres).filter((e): e is [string, string] => Boolean(e[1]))).toString();
  return useQuery<RapportTimesheets>({
    queryKey: ["rapports", "timesheets", q],
    placeholderData: keepPreviousData,
    ...lire<RapportTimesheets>(`/reports/timesheets${q ? `?${q}` : ""}`),
  });
}
export const useFinances = (annee: string | undefined) =>
  useQuery<Finances>({ queryKey: ["rapports", "finance", annee ?? ""], placeholderData: keepPreviousData, ...lire<Finances>(`/reports/finance${annee ? `?year=${annee}` : ""}`) });
