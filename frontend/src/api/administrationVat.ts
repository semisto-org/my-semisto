import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns } from "./administration";

// La TVA du trimestre d'Administratif (GET /my/administration/vat), réservée à
// la lentille `administratio`. Les montants sont en cents, au cent près de la
// v1 (`VatReturn`). Les types suivent l'entrée OpenAPI de la même route.

export type Choice = { value: string; label: string };

export type Missing = { key: string; level: "bloque" | "a_verifier"; label: string; help: string; fields: string[] };

export type Document = { id: number; name: string; url: string };

type SharedRecord = {
  id: number;
  date: string | null;
  label: string;
  counterpart: string | null;
  vat_number: string | null;
  rate: { value: string; label: string; multi: boolean };
  category: string | null;
  status: string;
  status_label: string;
  documents: Document[];
  receipt_required: boolean;
  origine_interne: string | null;
  internal_origin_label: string | null;
  ht: number;
  vat: number;
  ttc: number;
  number: string | null;
  missing: Missing[];
  locked: boolean;
  // Les champs que la cellule laisse corriger (liste blanche, verrou d'exercice).
  fields: string[];
  url: string;
};

export type ExpenseRecord = SharedRecord & {
  kind: "depense";
  zone: string;
  zone_label: string;
  nature: string | null;
  kind_label: string | null;
  autoliquidation: string | null;
  type: string;
  type_label: string;
  poles: { id: number; label: string }[];
  vat_reverse_charged: number;
};

export type RevenueRecord = SharedRecord & {
  kind: "recette" | "shop";
  section: string | null;
  section_label: string | null;
  pole: { id: number; label: string } | null;
};

export type RecordItem = ExpenseRecord | RevenueRecord;

export type Grid = { code: string; label: string; amount: number; total: boolean };

export type CheckItem = {
  kind: "depense" | "recette" | "mouvement";
  id: number;
  label: string;
  amount: number;
  url: string;
  date?: string | null;
  account?: string | null;
  memo?: string | null;
};

export type Vat = Pick<AdministrationHome, "context" | "bar"> & {
  subtitle: string;
  filters: {
    structures: { id: number; name: string }[];
    structure_id: number | null;
    fiscal_year: number | null;
    fiscal_years: { year: number; closing: boolean }[];
    quarters: { key: string; label: string }[];
    quarter: { key: string; label: string; start: string; finish: string; due_date: string };
  };
  franchise: { title: string; help: string } | null;
  lock: { fiscal_year: string; message: string } | null;
  summary: {
    revenues_excl_vat: number;
    revenues_incl_vat: number;
    expenses_excl_vat: number;
    expenses_incl_vat: number;
    result_excl_vat: number;
    balance: number;
    direction: "a_payer" | "a_recuperer";
    balance_label: string;
    verdict: { text: string; account: string | null } | null;
  };
  completeness: {
    ready: boolean;
    message: string | null;
    checks: { key: string; label: string; number: number; elements: CheckItem[]; other: number }[];
  };
  grids: {
    exits: Grid[];
    entries: Grid[];
    out_of_scope: { label: string; amount: number };
    balances: Grid[];
    note: string;
  } | null;
  allocation: {
    rows: { rate: string; label: string; expenses_excl_vat: number; expenses_vat: number; revenues_excl_vat: number; revenues_vat: number }[];
    total: { expenses_excl_vat: number; expenses_vat: number; revenues_excl_vat: number; revenues_vat: number };
    empty: string | null;
  };
  upload: {
    due_date: string;
    past_due_date: boolean;
    adjustments: {
      rows: { id: number; grid: string; label: string; amount: number; reason: string }[];
      grids: { code: string; label: string }[];
      editable: boolean;
    };
    declaration: {
      id: number;
      filed_on: string;
      paid_on: string | null;
      balance_cents: number;
      restitution_requested: boolean;
      notes: string | null;
      due_on: string;
      overdue: boolean;
      to_pay: boolean;
      paid: boolean;
      gaps: { code: string; label: string; filed: number; computed: number }[];
    } | null;
    intervat: { ready: boolean; missing: string[]; url: string };
  } | null;
  records: {
    tab: "expenses" | "revenues" | "shop";
    to_fix: boolean;
    columns: Columns;
    tabs: { key: "expenses" | "revenues" | "shop"; label: string; number: number; to_fix: number }[];
    rows: RecordItem[];
    empty: string | null;
  };
  options: {
    expense_rate: Choice[];
    revenue_rate: Choice[];
    zones: Choice[];
    kinds: Choice[];
    autoliquidation: Choice[];
    autoliquidation_belgique: Choice[];
    types: Choice[];
    expense_statuses: Choice[];
    revenue_statuses: Choice[];
    sections: Choice[];
    poles: { id: number; label: string }[];
    expense_categories: string[];
    revenue_categories: string[];
    contacts: string[];
  };
  gestures: { correct_records: boolean; submit: boolean };
  // intervat : avec restitution=1 quand le dépôt inscrit l'a demandée ; intervat_restitution :
  // avant le dépôt, le même fichier qui demande la restitution d'un crédit (null sans crédit).
  links: { expenses: string; revenues: string; listing: string; intervat: string; intervat_refund: string | null; structures: string };
};

// L'adresse de l'écran garde les noms de la v1 (`quarter`, comme les liens de
// l'échéancier) ; l'API lit `trimestre`.
export function vatQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  const copy: [string, string][] = [
    ["structure_id", "structure_id"],
    ["fiscal_year", "fiscal_year"],
    ["quarter", "quarter"],
    ["tab", "tab"],
    ["to_fix", "to_fix"],
  ];
  for (const [de, to] of copy) {
    const v = params.get(de);
    if (v) p.set(to, v);
  }
  const q = p.toString();
  return `/my/administration/vat${q ? `?${q}` : ""}`;
}

export function useVat(params: URLSearchParams, active: boolean) {
  const path = vatQuery(params);
  return useQuery<Vat>({
    queryKey: ["administratif", "tva", path],
    queryFn: ({ signal }) => api<{ vat: Vat }>(path, { signal }).then((r) => r.vat),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// Un champ d'une pièce (PATCH) : la réponse rend la page recalculée.
export function correctRecord(path: string, record: RecordItem, field: string, value: string | string[]) {
  const kind = record.kind === "depense" ? "expense" : "revenue";
  const filters = Object.fromEntries(new URLSearchParams(path.split("?")[1] ?? ""));
  return api<{ record: RecordItem; vat: Omit<Vat, "context" | "bar">; message: string }>(`/my/administration/vat/records/${kind}/${record.id}`, {
    method: "PATCH",
    body: { ...filters, field: field, value: value },
  });
}

export function addAdjustment(body: { structure_id: number | null; quarter: string; grid: string; amount_cents: number; reason: string }) {
  return api<unknown>("/administratio/vat-adjustments", { method: "POST", body: body });
}

// Le dépôt du trimestre (v1 `tva#declare`, `update_declaration`, `destroy_declaration`) :
// les gestes de /administratio/vat-declarations, réservés aux admins du hub.
export function registerUpload(body: { structure_id: number | null; quarter: string; filed_on: string; notes: string; restitution: boolean }) {
  return api<unknown>("/administratio/vat-declarations", { method: "POST", body: body });
}

export function noteUploadPayment(id: number, body: { paid_on?: string; notes: string }) {
  return api<unknown>(`/administratio/vat-declarations/${id}`, { method: "PATCH", body: body });
}

export function removeUpload(id: number) {
  return api<void>(`/administratio/vat-declarations/${id}`, { method: "DELETE" });
}

export function removeAdjustment(id: number) {
  return api<void>(`/administratio/vat-adjustments/${id}`, { method: "DELETE" });
}

// ── Le listing annuel des clients assujettis (v1 `tva#listing`) ──────────────

export type ClientListing = { vat_number: string; name: string; contact_id: number | null; turnover_cents: number; vat_cents: number; revenue_ids: number[] };

export type ListingClients = Pick<AdministrationHome, "context" | "bar"> & {
  year: number;
  years: number[];
  structure: { id: number; name: string } | null;
  structure_id: number | null;
  due_on: string;
  nihil: boolean;
  turnover_sum_cents: number;
  vat_sum_cents: number;
  clients: ClientListing[];
  below_threshold: ClientListing[];
  missing: { label: string; contact_id: number | null; turnover_cents: number; revenue_ids: number[] }[];
  ready: boolean;
  blockers: string[];
  // Pourquoi le fichier n'est pas prêt, en français ; « néant » n'est pas une panne.
  locks: string[];
  // Le fichier XML pour Intervat (un fichier rendu par l'API), seulement s'il est prêt.
  file?: string;
};

// L'adresse de l'écran dit `structure_id` et `annee` ; l'API lit les mêmes noms.
export function useListingVat(params: URLSearchParams, active: boolean) {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return useQuery<ListingClients>({
    queryKey: ["administratif", "tva-listing", q],
    queryFn: ({ signal }) => api<{ vat_listing: ListingClients }>(`/my/administration/vat/listing${q ? `?${q}` : ""}`, { signal }).then((r) => r.vat_listing),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}
