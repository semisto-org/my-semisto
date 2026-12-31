import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome } from "./administration";

// L'Échéancier d'Administratif (GET /my/administration/deadlines), réservé à
// la lentille `administratio` : les obligations d'UNE structure pour UN
// exercice, calculées comme en v1 (`AdministrativeCalendar`). Les types
// suivent l'entrée OpenAPI de la même route.

export type DueDateState = "done" | "late" | "soon" | "todo" | "not_applicable";

export type DueDate = {
  id: string;
  key: string;
  period: string;
  title: string;
  detail: string | null;
  help: string | null;
  due_date: string | null;
  state: DueDateState;
  state_label: string;
  source: "data" | "manual" | null;
  origin: string | null;
  done_on: string | null;
  done_by: string | null;
  note: string | null;
  own: boolean;
  row_id: number | null;
  link: string | null;
  gestures: { done: boolean; without_object: boolean; dismiss: boolean; reopen: boolean; delete_item: boolean; edit: boolean };
};

export type ScheduleContent = {
  structure: { id: number; name: string } | null;
  fiscal_year: { year: number; label: string; from: string | null; until: string | null };
  subtitle: string;
  no_structure: string | null;
  franchise: string | null;
  counts: { done: number; to_do: number; overdue: number; without_object: number; progress: number };
  next_one: { id: string; title: string; due_date: string | null } | null;
  month: { key: string; label: string; due_dates: DueDate[] }[];
  dismissed: { key: string; label: string; row_id: number | null }[];
};

export type Schedule = Pick<AdministrationHome, "context" | "bar"> & ScheduleContent;

export type WritingAnswer = { schedule: ScheduleContent; message: string };

// L'adresse de l'écran garde ses filtres (structure, exercice) ; l'échéance
// ouverte dans le tiroir et le formulaire d'ajout n'y vont pas.
export function scheduleQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/deadlines${q ? `?${q}` : ""}`;
}

export function useSchedule(params: URLSearchParams, active: boolean) {
  const path = scheduleQuery(params);
  return useQuery<Schedule>({
    queryKey: ["administratif", "echeancier", path],
    queryFn: ({ signal }) => api<{ schedule: Schedule }>(path, { signal }).then((r) => r.schedule),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export const all = (e: ScheduleContent) => e.month.flatMap((m) => m.due_dates);

type State = { status: "done" | "not_applicable" | "todo"; done_on?: string; notes?: string };

// Un état posé sur une échéance : une échéance propre se modifie (PATCH de sa
// ligne) ; une obligation du catalogue reçoit son état pour l'exercice (POST,
// qui reprend la ligne si elle existe), comme les gestes de la v1.
export function setState(structureId: number, year: number, e: DueDate, state: State) {
  if (e.own && e.row_id) return editRow(e.row_id, state);
  return api<WritingAnswer>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: e.key, year: year, period: e.period, ...state },
  });
}

// « Ne concerne pas la structure » : sans objet pour tous les exercices.
export function dismiss(structureId: number, year: number, key: string) {
  return api<WritingAnswer>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: key, year: 0, period: "", status: "not_applicable", fiscal_year: year },
  });
}

export function addDueDate(structureId: number, year: number, v: { title: string; due_on: string; notes: string }) {
  return api<WritingAnswer>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: "custom", year: year, ...v },
  });
}

export function editRow(id: number, fields: Partial<State> & { title?: string; due_on?: string }) {
  return api<WritingAnswer>(`/my/administration/deadlines/${id}`, { method: "PATCH", body: fields });
}

// Retirer la ligne : l'obligation redevient ce que les données en disent (ou
// l'exclusion est levée) ; une échéance propre est supprimée.
export function removeRow(id: number, year: number) {
  return api<WritingAnswer>(`/my/administration/deadlines/${id}?fiscal_year=${year}`, { method: "DELETE" });
}
