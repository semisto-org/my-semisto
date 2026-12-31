import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, JournalEvent, Option } from "./administration";

// Les exercices d'une structure (GET /my/administration/fiscal-years et
// /exercices/:id), réservés à la lentille `administratio` ; les gestes aux
// admins du hub. Les types suivent les entrées OpenAPI des mêmes routes.

export type State = { key: "closed" | "to_close" | "current"; label: string };

export type FiscalYearRow = {
  id: number;
  label: string;
  period: string;
  year: number;
  state: State;
  revenues_cents: number;
  expenses_cents: number;
  result_cents: number;
};

export type FiscalYearList = Pick<AdministrationHome, "context" | "bar"> & {
  structure: { id: number; name: string };
  subtitle: string;
  help: string;
  admin: boolean;
  fiscal_years: FiscalYearRow[];
};

export type Check = {
  key: string;
  blocking: boolean;
  level: string;
  label: string;
  help: string;
  number: number;
  elements: { label: string; detail: string | null; url: string | null; fiscal_year_id?: number }[];
  plus: string | null;
};

export type OpenRecords = {
  title: string;
  help: string;
  total_cents: number;
  elements: { id: number; reference: string | null; label: string; party: string | null; total_cents: number; url: string }[];
  plus: string | null;
};

export type LegalState = {
  key: string;
  label: string;
  rows: { label: string; cents: number; previous_cents: number | null }[];
  total: { label: string; cents: number; previous_cents: number | null };
};

export type FiscalYearRecord = FiscalYearRow & {
  structure: { id: number; name: string };
  closing: { text: string; effect: string; seal: string | null } | null;
  base: string;
  figures: { revenues_cents: number; expenses_cents: number; result_cents: number; treasury_cents: number; treasury_on: string };
  checks: Check[] | null;
  cloturable: boolean;
  categories: { revenues: { category: string; cents: number }[]; expenses: { category: string; cents: number }[] };
  treasury: {
    opening_on: string;
    closing_on: string;
    accounts: { name: string; opening_cents: number; entries_cents: number; outputs_cents: number; closing_cents: number }[];
  };
  debts_title: string;
  debts: OpenRecords;
  receivables: OpenRecords;
  records: { label: string; text: string }[];
  annual_accounts: {
    help: string;
    columns: { fiscal_year: string; previous: string | null };
    states: LegalState[];
    sections_help: string;
    patrimoine: { key: string; label: string; total_cents: number; rows: { label: string; cents: number }[] }[];
    pdf: { label: string; url: string };
  };
  annex: {
    title: string;
    frozen: boolean;
    amount_to: string;
    patrimoine: { key: string; label: string; line_items: { key: string; label: string; computed: boolean; cents: number }[] }[];
    texts: { key: string; label: string; value: string | null; help: string | null }[];
  };
  approval: {
    step: "running" | "to_close" | "to_approve" | "to_file" | "filed";
    overdue: boolean;
    text: string;
    waiver: string | null;
    help: string;
    assembly_id: number | null;
    waiver_granted: boolean;
    submitted_on: string | null;
    assemblies: Option[];
    new_assembly: string;
  };
  gestures: { close: boolean; reopen: boolean; annex: boolean; approval: boolean };
  confirmations: { close: string; reopen: string };
  journal: JournalEvent[];
};

export function fiscalYearQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/fiscal-years${q ? `?${q}` : ""}`;
}

export function useFiscalYears(params: URLSearchParams, active: boolean) {
  const path = fiscalYearQuery(params);
  return useQuery<FiscalYearList>({
    queryKey: ["administratif", "exercices", path],
    queryFn: ({ signal }) => api<{ administration_fiscal_years: FiscalYearList }>(path, { signal }).then((r) => r.administration_fiscal_years),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useFiscalYearRecord(id: number | null) {
  return useQuery<FiscalYearRecord>({
    queryKey: ["administratif", "exercice-fiche", id],
    queryFn: ({ signal }) => api<{ fiscal_year: FiscalYearRecord }>(`/my/administration/fiscal-years/${id}`, { signal }).then((r) => r.fiscal_year),
    enabled: id !== null,
  });
}

export type ActionResult = { fiscal_year: FiscalYearRecord; message: string };

export const closeFiscalYear = (id: number) => api<ActionResult>(`/my/administration/fiscal-years/${id}/close`, { method: "POST", body: {} });
export const reopenFiscalYear = (id: number, reason: string) => api<ActionResult>(`/my/administration/fiscal-years/${id}/reopen`, { method: "POST", body: { reason: reason } });
export const saveAnnex = (id: number, annex: Record<string, unknown>) =>
  api<ActionResult>(`/my/administration/fiscal-years/${id}/annex`, { method: "PATCH", body: { annex: annex } });
export const saveApproval = (id: number, approval: { assembly_id: string | null; waiver_granted: boolean; submitted_on: string | null }) =>
  api<ActionResult>(`/my/administration/fiscal-years/${id}/approval`, { method: "PATCH", body: { approval: approval } });
