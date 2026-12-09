import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Ratio } from "../ui/RatioHeures";
import type { TravailAssigne } from "./personTasks";

// Les rapports du hub (v1 `/reports/*`, ISC-39) : lecture seule, vus avec MES
// droits (`Recording.visible_to`), dans le hub courant.

export type Synthese = { total_hours: number; projects: { id: number; name: string; hours: number }[] };
export type Echeances = { horizon_days: number; items: TravailAssigne[] };
export type EnRetard = { buckets: Record<"today" | "this_week" | "last_week" | "older", TravailAssigne[]>; total: number };
export type NonAssignes = { items: TravailAssigne[] };
export type Debit = { days: number; kind: string; series: { date: string; added: number; completed: number }[] };

export type JalonFrise = { date: string; title: string; kind: "todo" | "card" | "event"; percent: number };
export type BarreFrise = {
  project: { id: number; name: string };
  starts_on: string;
  ends_on: string;
  offset_percent: number;
  width_percent: number;
  milestones: JalonFrise[];
};
export type Frise = { weeks: number; on: string; from: string; to: string; today_percent: number; bars: BarreFrise[] };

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

export type CarteColline = {
  project: { id: number; name: string };
  todoset_id: number;
  updated_at: string;
  lists: { id: number; title: string; position: number; color: string }[];
};
export type Collines = { window_days: number; cards: CarteColline[] };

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

export const useSynthese = () => useQuery<Synthese>({ queryKey: ["rapports", "overview"], ...lire<Synthese>("/reports/overview") });
export const useAVenir = (jours: number) =>
  useQuery<Echeances>({ queryKey: ["rapports", "upcoming", jours], placeholderData: keepPreviousData, ...lire<Echeances>(`/reports/upcoming?within_days=${jours}`) });
export const useEnRetard = () => useQuery<EnRetard>({ queryKey: ["rapports", "overdue"], ...lire<EnRetard>("/reports/overdue") });
export const useNonAssignes = () => useQuery<NonAssignes>({ queryKey: ["rapports", "unassigned"], ...lire<NonAssignes>("/reports/unassigned") });
export const useDebit = (jours: number, kind: string) =>
  useQuery<Debit>({ queryKey: ["rapports", "throughput", jours, kind], placeholderData: keepPreviousData, ...lire<Debit>(`/reports/throughput?days=${jours}&kind=${kind}`) });
export function useRapportTimesheets(filtres: { from?: string; to?: string; person_id?: string; project_id?: string }) {
  const q = new URLSearchParams(Object.entries(filtres).filter((e): e is [string, string] => Boolean(e[1]))).toString();
  return useQuery<RapportTimesheets>({
    queryKey: ["rapports", "timesheets", q],
    placeholderData: keepPreviousData,
    ...lire<RapportTimesheets>(`/reports/timesheets${q ? `?${q}` : ""}`),
  });
}
export const useFrise = (on: string | undefined, weeks: number) => {
  const q = new URLSearchParams({ weeks: String(weeks), ...(on ? { on } : {}) }).toString();
  return useQuery<Frise>({ queryKey: ["rapports", "lineup", q], placeholderData: keepPreviousData, ...lire<Frise>(`/reports/lineup?${q}`) });
};
export const useFinances = (annee: string | undefined) =>
  useQuery<Finances>({ queryKey: ["rapports", "finance", annee ?? ""], placeholderData: keepPreviousData, ...lire<Finances>(`/reports/finance${annee ? `?year=${annee}` : ""}`) });
export const useCollines = () => useQuery<Collines>({ queryKey: ["rapports", "hilltop"], ...lire<Collines>("/reports/hilltop") });
