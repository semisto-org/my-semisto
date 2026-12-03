import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Ratio } from "../ui/RatioHeures";

// GET /api/v1/my/timesheets/report : « Mes heures » en lecture
// (app/models/my_timesheets_report.rb, la requête v1 `Reports::TimesheetQuery`).

export type Preset = "month" | "quarter" | "year" | "all";
export type Nature = "billable" | "beyond_package" | "volunteer";

export type TimesheetEntry = {
  id: number;
  worked_on: string; // AAAA-MM-JJ
  project: { id: number; name: string } | null;
  description: string | null;
  hours: number;
  nature: Nature;
  kilometers: number;
  kilometers_locked: boolean;
  edit_url: string;
};

export type ProjectHours = {
  project_id: number;
  name: string;
  hours: number;
  within_package_hours: number;
  beyond_package_hours: number;
  volunteer_hours: number;
  reporting_url: string | null;
};

export type MyTimesheets = {
  from: string;
  to: string;
  preset: Preset | null;
  ratio: Ratio;
  by_project: ProjectHours[];
  entries: TimesheetEntry[];
  csv_url: string;
};

// `range` : soit un preset, soit deux dates ; vide, le serveur prend l'année en cours.
export function useMyTimesheets(range: { preset?: string; from?: string; to?: string }) {
  const params = new URLSearchParams(Object.entries(range).filter((e): e is [string, string] => Boolean(e[1])));
  const query = params.toString();
  return useQuery<MyTimesheets>({
    queryKey: ["my-timesheets", query],
    // Pendant qu'une autre plage se charge, la précédente reste affichée.
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) => api<{ my_timesheets: MyTimesheets }>(`/my/timesheets/report${query ? `?${query}` : ""}`, { signal }).then((r) => r.my_timesheets),
  });
}
