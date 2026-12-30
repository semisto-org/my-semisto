import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Ratio } from "../ui/HoursRatio";
import type { AssignedWork } from "./personTasks";

// Les rapports du hub (v1 `/reports/*`, ISC-39) : lecture seule, vus avec MES
// droits (`Recording.visible_to`), dans le hub courant.

export type DueDates = { horizon_days: number; items: AssignedWork[] };
export type Overdue = { buckets: Record<"today" | "this_week" | "last_week" | "older", AssignedWork[]>; total: number };
export type NotAssigned = { items: AssignedWork[] };

export type FinanceRow = { label: string; revenues_cents: number; expenses_cents: number; balance_cents: number };
export type Finances = {
  year: number;
  years: number[];
  total_revenues_cents: number;
  total_expenses_cents: number;
  balance_cents: number;
  unallocated_expenses_cents: number;
  by_pole: FinanceRow[];
  by_project: FinanceRow[];
};

export type TimesheetRow = {
  id: number;
  label: string;
  hours: number;
  within_package_hours: number;
  beyond_package_hours: number;
  volunteer_hours: number;
};
export type TimesheetReport = {
  from: string;
  to: string;
  person_id: number | null;
  project_id: number | null;
  people: { id: number; display_name: string }[];
  projects: { id: number; name: string }[];
  ratio: Ratio;
  by_person: TimesheetRow[];
  by_project: TimesheetRow[];
};

const read = <T,>(path: string) => ({ queryFn: ({ signal }: { signal: AbortSignal }) => api<T>(path, { signal }) });

export const useUpcoming = (days: number) =>
  useQuery<DueDates>({ queryKey: ["rapports", "upcoming", days], placeholderData: keepPreviousData, ...read<DueDates>(`/reports/upcoming?within_days=${days}`) });
export const useOverdue = () => useQuery<Overdue>({ queryKey: ["rapports", "overdue"], ...read<Overdue>("/reports/overdue") });
export const useNotAssigned = () => useQuery<NotAssigned>({ queryKey: ["rapports", "unassigned"], ...read<NotAssigned>("/reports/unassigned") });
export function useTimesheetReport(filters: { from?: string; to?: string; person_id?: string; project_id?: string }) {
  const q = new URLSearchParams(Object.entries(filters).filter((e): e is [string, string] => Boolean(e[1]))).toString();
  return useQuery<TimesheetReport>({
    queryKey: ["rapports", "timesheets", q],
    placeholderData: keepPreviousData,
    ...read<TimesheetReport>(`/reports/timesheets${q ? `?${q}` : ""}`),
  });
}
export const useFinances = (year: string | undefined) =>
  useQuery<Finances>({ queryKey: ["rapports", "finance", year ?? ""], placeholderData: keepPreviousData, ...read<Finances>(`/reports/finance${year ? `?year=${year}` : ""}`) });
