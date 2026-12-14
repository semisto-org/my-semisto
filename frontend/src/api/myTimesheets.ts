import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Ratio } from "../ui/RatioHeures";
import { myBarQueryKey } from "./myBar";

// « Mes heures » (app/models/my_timesheets_report.rb, la requête v1
// `Reports::TimesheetQuery`) : GET /my/timesheets/report en lecture, et les
// écritures de l'écran v1 par l'API : POST /timesheets, PATCH /timesheets/{id}
// (`Timesheet#corriger`, verrou des kilomètres) et DELETE /recordings/{id}
// (corbeille, `Timesheet#trashable_by?`).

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
  trashable: boolean;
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

// GET /my/timesheets/form : de quoi saisir (le panneau v1 « Nouveau timesheet »).
export type TimesheetForm = {
  today: string;
  note_max: number;
  designer_url: string;
  groups: { label: string; projects: { id: number; name: string }[] }[];
  today_entries: { id: number; project: string | null; hours: number; nature: Nature }[];
};

export function useTimesheetForm(enabled: boolean) {
  return useQuery<TimesheetForm>({
    queryKey: ["timesheet-form"],
    enabled,
    queryFn: ({ signal }) => api<{ timesheet_form: TimesheetForm }>("/my/timesheets/form", { signal }).then((r) => r.timesheet_form),
  });
}

// Les champs que l'API lit : la nature voyage en deux booléens, comme en v1.
export type TimesheetFields = {
  worked_on?: string;
  hours?: string;
  kilometers?: string;
  description?: string;
  phase?: string;
  billable?: boolean;
  beyond_package?: boolean;
};

export const natureEnChamps = (n: Nature) => ({ billable: n !== "volunteer", beyond_package: n === "beyond_package" });

// Après une écriture, le résumé, le ratio, les mois et les lignes du jour se
// relisent : une date déplace une ligne, des heures changent les sous-totaux.
function useRelire() {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["my-timesheets"] }),
      client.invalidateQueries({ queryKey: ["timesheet-form"] }),
      client.invalidateQueries({ queryKey: ["timesheet"] }),
      // The hours of today in the My Bar.
      client.invalidateQueries({ queryKey: myBarQueryKey }),
    ]);
}

// La fiche d'un événement ou d'une réunion porte aussi des lignes d'heures :
// une modification ou une corbeille s'y relit.
function useRelireAvecFiches() {
  const client = useQueryClient();
  const relire = useRelire();
  return () => Promise.all([relire(), client.invalidateQueries({ queryKey: ["meetings", "page"] })]);
}

export function useCreateTimesheet() {
  const relire = useRelire();
  return useMutation({
    mutationFn: (champs: TimesheetFields & { project_id: number }) => api("/timesheets", { method: "POST", body: champs }),
    onSuccess: relire,
  });
}

export function useUpdateTimesheet() {
  const relire = useRelireAvecFiches();
  return useMutation({
    mutationFn: ({ id, champs }: { id: number; champs: TimesheetFields }) => api(`/timesheets/${id}`, { method: "PATCH", body: champs }),
    onSuccess: relire,
  });
}

export function useTrashTimesheet() {
  const relire = useRelireAvecFiches();
  return useMutation({
    mutationFn: (id: number) => api(`/recordings/${id}`, { method: "DELETE" }),
    // Une ligne déjà partie (404) se relit aussi : la liste la perd.
    onSettled: relire,
  });
}

// GET /timesheets/{id} : MA ligne, pour l'écran de correction complet (v1
// `timesheets#edit`), avec la phase que « Mes heures » ne porte pas.
export type TimesheetLine = {
  id: number;
  project: { id: number; name: string } | null;
  worked_on: string;
  hours: number;
  nature: Nature;
  kilometers: number;
  kilometers_locked: boolean;
  description: string | null;
  phase: string | null;
  trashable: boolean;
};

export function useTimesheet(id: string | undefined) {
  return useQuery<TimesheetLine>({
    queryKey: ["timesheet", id],
    enabled: Boolean(id),
    retry: false,
    queryFn: ({ signal }) => api<{ timesheet: TimesheetLine }>(`/timesheets/${id}`, { signal }).then((r) => r.timesheet),
  });
}
