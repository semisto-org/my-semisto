import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns } from "./administration";

// Les factures d'achat reçues par Peppol (GET /my/administration/peppol et
// /peppol/:id), réservées à la lentille `administratio`. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type Payment = { paid: boolean; label: string };
export type Status = { key: string; label: string };
export type ExpenseLink = { id: number; name: string; url: string };

export type ToProcessRow = {
  id: number;
  date: string | null;
  supplier: string;
  vat: string | null;
  number: string | null;
  subject: string | null;
  ttc_cents: number;
  credit_note: boolean;
  payment: Payment;
  pdf: boolean;
};

export type ProcessedRow = {
  id: number;
  date: string | null;
  name: string;
  supplier: string | null;
  number: string | null;
  status: Status;
  by: string | null;
  processed_on: string | null;
  ttc_cents: number;
  credit_note: boolean;
  expense: ExpenseLink | null;
  put_back: boolean;
};

export type PeppolView = "to_process" | "processed";

export type PeppolList = Pick<AdministrationHome, "context" | "bar"> & {
  view: PeppolView;
  counts: { to_process: number; processed: number };
  columns: Columns;
  rows: (ToProcessRow | ProcessedRow)[];
  total: number;
  cap: number;
  truncated: boolean;
  totals: { ttc_cents: number };
};

export type CandidateExpense = {
  id: number;
  name: string;
  date: string | null;
  gap: string | null;
  supplier: string | null;
  reference: string | null;
  status: Status;
  ttc_cents: number;
  gap_cents: number;
  justifiee: boolean;
  url: string;
  // Le message de l'exercice clôturé qui la fige, ou null.
  lock: string | null;
};

export type Proposal = CandidateExpense & {
  level: { key: "sur" | "probable" | "faible"; label: string };
  reasons: string[];
  alerts: string[];
  best: boolean;
};

export type PeppolRecord = {
  id: number;
  name: string;
  status: Status;
  date: string | null;
  number: string | null;
  subject: string | null;
  communication: string | null;
  supplier: { name: string | null; vat: string | null; email: string | null; pays: string | null };
  ht_cents: number;
  vat_cents: number;
  ttc_cents: number;
  vat_groups: { rate: string; ht_cents: number; vat_cents: number }[];
  credit_note: boolean;
  received: string | null;
  payment: Payment;
  pdf: { name: string; url: string } | null;
  processing: { by: string | null; le: string | null; expense: ExpenseLink | null } | null;
  gestures: { create: boolean; attach: boolean; dismiss: boolean; put_back: boolean };
  // Seulement tant qu'elle attend.
  creation_lock?: string | null;
  proposals?: Proposal[];
  search_query?: { q: string | null; results: CandidateExpense[] };
};

export function peppolQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  if (params.get("view") === "processed") p.set("view", "processed");
  const q = p.toString();
  return `/my/administration/peppol${q ? `?${q}` : ""}`;
}

export function usePeppol(params: URLSearchParams, active: boolean) {
  const path = peppolQuery(params);
  return useQuery<PeppolList>({
    queryKey: ["administratif", "peppol", path],
    queryFn: ({ signal }) => api<{ administration_peppol: PeppolList }>(path, { signal }).then((r) => r.administration_peppol),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function usePeppolRecord(id: number | null, q: string) {
  return useQuery<PeppolRecord>({
    queryKey: ["administratif", "peppol-fiche", id, q],
    queryFn: ({ signal }) =>
      api<{ invoice: PeppolRecord }>(`/my/administration/peppol/${id}${q ? `?${new URLSearchParams({ q })}` : ""}`, { signal }).then((r) => r.invoice),
    enabled: id !== null,
    // Une nouvelle recherche garde la fiche en place ; une autre facture, jamais.
    placeholderData: (before, query) => (query?.queryKey[2] === id ? before : undefined),
  });
}

export type ActionResult = { invoice: PeppolRecord; expense?: ExpenseLink; message: string };

export function peppolAction(id: number, action: "create" | "attach" | "dismiss" | "restore", body: Record<string, unknown> = {}) {
  return api<ActionResult>(`/my/administration/peppol/${id}/${action}`, { method: "POST", body: body });
}

export function recordPeppol() {
  return api<{ statement: { fetched: number; errors: number; message: string; to_process: number } }>("/my/administration/peppol/fetch", {
    method: "POST",
    body: {},
  }).then((r) => r.statement);
}
