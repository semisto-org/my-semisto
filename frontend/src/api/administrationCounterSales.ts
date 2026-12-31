import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import { readAmount } from "../lib/enteredAmount";
import type { AdministrationHome, Columns, Option } from "./administration";

// Le Comptoir d'Administratif (A15) : les produits (GET /my/administration/products)
// et les ventes (GET /my/administration/sales, /ventes/:id, /ventes/formulaire),
// réservés à la lentille `administratio`. Les types suivent les entrées OpenAPI
// des mêmes routes. Les montants sont en cents, TVA comprise.

type Shell = Pick<AdministrationHome, "context" | "bar">;

// La structure et l'exercice de la barre passent à l'API ; le reste de
// l'adresse (tiroir, mode) reste à l'écran.
function frame(base: string, params: URLSearchParams) {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `${base}${q ? `?${q}` : ""}`;
}

// ── Les produits ─────────────────────────────────────────────────────────────

export type ProductValues = {
  name: string;
  sku: string;
  price_euros: string;
  vat_rate: string;
  stock_quantity: string;
  stock_kind: string;
  active: string;
  description: string;
};

export type ProductRow = {
  id: number;
  name: string;
  sku: string | null;
  vat_rate: string;
  price: number;
  stock: number;
  in_stock: boolean;
  value: number;
  stock_kind: string;
  active: boolean;
  description: string | null;
  field_values: ProductValues;
};

export type ProductOptions = { rate: Option[]; types_stock: Option[]; states: Option[]; default_rate: string };

export type ProductList = Shell & {
  columns: Columns;
  rows: ProductRow[];
  total: number;
  totals: { stock: number; value: number };
  options: ProductOptions;
};

export function useProducts(params: URLSearchParams, active: boolean) {
  const path = frame("/my/administration/products", params);
  return useQuery<ProductList>({
    queryKey: ["administratif", "produits", path],
    queryFn: ({ signal }) => api<{ administration_products: ProductList }>(path, { signal }).then((r) => r.administration_products),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function saveProductField(id: number, field: string, value: string | string[]) {
  return api<{ row: ProductRow }>(`/my/administration/products/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.row);
}

export function saveProduct(id: number | null, body: Partial<ProductValues>) {
  return api<{ product: ProductRow }>(id ? `/my/administration/products/${id}` : "/my/administration/products", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.product);
}

export function deleteProduct(id: number) {
  return api<void>(`/my/administration/products/${id}`, { method: "DELETE" });
}

// ── Les ventes ───────────────────────────────────────────────────────────────

export type Buyer = { contact: boolean; name: string; url: string | null };

export type SaleRow = {
  id: number;
  date: string | null;
  articles: string;
  buyer: Buyer;
  payment_method: string;
  note: string | null;
  total: number;
  // Le message de l'exercice clôturé qui fige la vente, ou null.
  frozen: string | null;
  note_multiligne: boolean;
  field_values: { sold_at: string | null; payment_method: string; note: string };
};

export type SaleList = Shell & {
  columns: Columns;
  rows: SaleRow[];
  total: number;
  cap: number;
  truncated: boolean;
  totals: { total: number };
  none: boolean;
  options: { payments: Option[] };
};

export type SaleInputRow = {
  id?: number | null;
  shop_product_id: string | null;
  product_name: string;
  unit_price_euros: string;
  quantity: string;
  vat_rate: string;
  _destroy?: boolean;
};

export type SaleRecord = {
  id: number;
  date: string | null;
  articles: string;
  payment: Option;
  purchaser: Buyer;
  note: string | null;
  total_cents: number;
  rows: { id: number; product: string; price_cents: number; quantity: number; rate: string; total_cents: number }[];
  allocation: { rate: string; ht_cents: number; vat_cents: number; ttc_cents: number }[];
  revenues: { id: number; number: string | null; rate: string; total_cents: number; reconciled: boolean }[];
  closed_fiscal_year: string | null;
  reconciled: boolean;
  deletion: { possible: boolean; reason_required: boolean; refusal: string | null };
  form: {
    sold_at: string | null;
    payment_method: string;
    contact_id: string | null;
    contact: string | null;
    customer_label: string;
    note: string;
    rows: SaleInputRow[];
  };
};

export type ProductInSale = { id: number; name: string; price_cents: number; price: string; rate: string; rate_label: string; stock: number };

export type SaleForm = { products: ProductInSale[]; rate: Option[]; default_rate: string; payments: Option[]; date: string };

export function useSales(params: URLSearchParams, active: boolean) {
  const path = frame("/my/administration/sales", params);
  return useQuery<SaleList>({
    queryKey: ["administratif", "ventes", path],
    queryFn: ({ signal }) => api<{ administration_sales: SaleList }>(path, { signal }).then((r) => r.administration_sales),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useSale(id: number | null) {
  return useQuery<SaleRecord>({
    queryKey: ["administratif", "vente", id],
    queryFn: ({ signal }) => api<{ sale: SaleRecord }>(`/my/administration/sales/${id}`, { signal }).then((r) => r.sale),
    enabled: id !== null,
  });
}

export function useSaleForm(active: boolean) {
  return useQuery<SaleForm>({
    queryKey: ["administratif", "vente-formulaire"],
    queryFn: ({ signal }) => api<{ form: SaleForm }>("/my/administration/sales/form", { signal }).then((r) => r.form),
    enabled: active,
  });
}

export function saveSaleField(id: number, field: string, value: string | string[]) {
  return api<{ row: SaleRow }>(`/my/administration/sales/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.row);
}

export function saveSale(id: number | null, body: Record<string, unknown>) {
  return api<{ sale: SaleRecord }>(id ? `/my/administration/sales/${id}` : "/my/administration/sales", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.sale);
}

export function deleteSale(id: number) {
  return api<void>(`/my/administration/sales/${id}`, { method: "DELETE" });
}

// Un montant en cents, tel qu'on le lit à l'écran pendant la saisie (« 1 234,56 »,
// « 12.345,67 ») : `readAmount`, la même lecture que l'API (`EnteredAmount`), pour
// le total qui suit la frappe ; vide vaut 0. Illisible : null (l'API le refusera).
export const centsEntered = (text: string): number | null => (text.replace(/[\s\u00a0\u202f€]/g, "") ? readAmount(text) : 0);

// Une quantité tapée : un nombre entier, sinon null.
export const inputQuantity = (text: string) => (/^\d+$/.test(text.trim()) ? Number(text.trim()) : null);
