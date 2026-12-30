import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Ratio } from "../ui/HoursRatio";
import type { AssignedWork } from "./personTasks";

// Les rapports du hub (v1 `/reports/*`, ISC-39) : lecture seule, vus avec MES
// droits (`Recording.visible_to`), dans le hub courant.

export type Summary = { total_hours: number; projects: { id: number; name: string; hours: number }[] };
export type DueDates = { horizon_days: number; items: AssignedWork[] };
export type Overdue = { buckets: Record<"today" | "this_week" | "last_week" | "older", AssignedWork[]>; total: number };
export type NotAssigned = { items: AssignedWork[] };
export type Debit = { days: number; kind: string; series: { date: string; added: number; completed: number }[] };

export type TimelineMilestone = { date: string; title: string; kind: "todo" | "card" | "event"; percent: number };
export type TimelineBar = {
  project: { id: number; name: string };
  starts_on: string;
  ends_on: string;
  offset_percent: number;
  width_percent: number;
  milestones: TimelineMilestone[];
};
export type Timeline = { weeks: number; on: string; from: string; to: string; today_percent: number; bars: TimelineBar[] };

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

export type HillCard = {
  project: { id: number; name: string };
  todoset_id: number;
  updated_at: string;
  lists: { id: number; title: string; position: number; color: string }[];
};
export type Hills = { window_days: number; cards: HillCard[] };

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

export const useSummary = () => useQuery<Summary>({ queryKey: ["rapports", "overview"], ...read<Summary>("/reports/overview") });
export const useUpcoming = (days: number) =>
  useQuery<DueDates>({ queryKey: ["rapports", "upcoming", days], placeholderData: keepPreviousData, ...read<DueDates>(`/reports/upcoming?within_days=${days}`) });
export const useOverdue = () => useQuery<Overdue>({ queryKey: ["rapports", "overdue"], ...read<Overdue>("/reports/overdue") });
export const useNotAssigned = () => useQuery<NotAssigned>({ queryKey: ["rapports", "unassigned"], ...read<NotAssigned>("/reports/unassigned") });
export const useDebit = (days: number, kind: string) =>
  useQuery<Debit>({ queryKey: ["rapports", "throughput", days, kind], placeholderData: keepPreviousData, ...read<Debit>(`/reports/throughput?days=${days}&kind=${kind}`) });
export function useTimesheetReport(filters: { from?: string; to?: string; person_id?: string; project_id?: string }) {
  const q = new URLSearchParams(Object.entries(filters).filter((e): e is [string, string] => Boolean(e[1]))).toString();
  return useQuery<TimesheetReport>({
    queryKey: ["rapports", "timesheets", q],
    placeholderData: keepPreviousData,
    ...read<TimesheetReport>(`/reports/timesheets${q ? `?${q}` : ""}`),
  });
}
export const useTimeline = (on: string | undefined, weeks: number) => {
  const q = new URLSearchParams({ weeks: String(weeks), ...(on ? { on } : {}) }).toString();
  return useQuery<Timeline>({ queryKey: ["rapports", "lineup", q], placeholderData: keepPreviousData, ...read<Timeline>(`/reports/lineup?${q}`) });
};
export const useFinances = (year: string | undefined) =>
  useQuery<Finances>({ queryKey: ["rapports", "finance", year ?? ""], placeholderData: keepPreviousData, ...read<Finances>(`/reports/finance${year ? `?year=${year}` : ""}`) });
export const useHills = () => useQuery<Hills>({ queryKey: ["rapports", "hilltop"], ...read<Hills>("/reports/hilltop") });
