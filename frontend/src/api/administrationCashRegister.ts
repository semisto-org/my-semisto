import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns } from "./administration";

// La Caisse d'Administratif (GET /my/administration/cash), réservée à la
// lentille `administratio` : UNE structure à la fois, son solde sur toutes
// les dates, les mouvements de l'exercice. Les écritures passent par
// /administratio/transactions, avec les gardes du modèle (verrou d'exercice,
// mouvement figé, motif de suppression).

export type TransactionRow = {
  id: number;
  date: string;
  amount_cents: number;
  counterpart: string | null;
  memo: string | null;
  category: string | null;
  status: string;
  source: string;
  cash_account_id: number;
  direction: "in" | "out";
  source_kind: "manual" | "bank" | "cash";
  reconciled_document: {
    type: string;
    id: number;
    name: string | null;
    url: string | null;
  } | null;
  frozen: "cash_piece" | "bank" | "reconciled" | null;
  fiscal_locked: boolean;
  edit_fields: string[];
  deletable: boolean;
};

export type Closing = { from: string; until: string; label: string };

export type CashRegister = Pick<AdministrationHome, "context" | "bar"> & {
  cash_register: { id: number; name: string; structure_id: number };
  balance: { cents: number; entries: number; exits: number; negatif: boolean };
  period: { from: string; until: string } | null;
  totals: { number: number; entries: number; exits: number; net: number };
  columns: Columns;
  rows: TransactionRow[];
  cap: number;
  truncated: boolean;
  closings: Closing[];
  categories: string[];
  ledger_url: string;
};

export const CASH_REGISTER_FILTERS = ["structure_id", "fiscal_year"] as const;

export function cashRegisterQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of CASH_REGISTER_FILTERS) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/cash${q ? `?${q}` : ""}`;
}

export function useCashRegister(params: URLSearchParams, active: boolean) {
  const path = cashRegisterQuery(params);
  return useQuery<CashRegister>({
    queryKey: ["administratif", "caisse", path],
    queryFn: ({ signal }) => api<{ administration_cash_register: CashRegister }>(path, { signal }).then((r) => r.administration_cash_register),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export type TransactionInput = {
  date?: string;
  direction?: "in" | "out";
  amount_euros?: string;
  counterpart?: string;
  memo?: string;
  category?: string;
};

// Les montants partent tels qu'on les a tapés : le serveur les lit comme
// `readAmount`, et refuse ce qui ne se lit pas.
export const createTransaction = (cashRegister: number, fields: TransactionInput) =>
  api<unknown>("/administratio/transactions", {
    method: "POST",
    body: { cash_account_id: cashRegister, ...fields },
  });

export const editTransaction = (id: number, fields: TransactionInput) =>
  api<unknown>(`/administratio/transactions/${id}`, {
    method: "PATCH",
    body: fields,
  });

// UNE cellule du tableau, comme la v1 (date, tiers, libellé, catégorie, entrée, sortie).
export const transactionField = (id: number, field: string, value: string) =>
  api<{ transaction: TransactionRow }>(`/administratio/transactions/${id}/field`, { method: "PATCH", body: { field: field, value: value } });

// Un mouvement saisi à la main demande un motif, gardé au journal des pièces.
export const deleteTransaction = (id: number, reason: string) =>
  api<void>(`/administratio/transactions/${id}`, {
    method: "DELETE",
    body: { reason: reason },
  });
