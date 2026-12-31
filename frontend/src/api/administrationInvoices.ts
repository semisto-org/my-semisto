import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { ApiError, api } from "./client";
import { refusalMessage, refusalOf, type AdministrationHome, type Columns, type Option } from "./administration";

// Les factures de vente d'Administratif : le tableau (GET /my/administration/invoices),
// la fiche (/factures/:id), le formulaire d'un brouillon (/factures/formulaire),
// les gestes d'argent (émettre, envoyer, marquer comme envoyée, note de crédit,
// dupliquer, supprimer) et le message des factures envoyées par courriel
// (/modeles-factures). Les montants sont en cents.

type Shell = Pick<AdministrationHome, "contexte" | "barre">;

export type InvoiceRow = {
  id: number;
  kind: "invoice" | "credit_note";
  status: "draft" | "issued";
  number: number | null;
  reference: string | null;
  label: string;
  title: string;
  buyer_name: string | null;
  structure: { id: number; name: string } | null;
  pole: { id: number; name: string } | null;
  issue_date: string | null;
  due_date: string | null;
  amount_excl_vat_cents: number;
  total_incl_vat_cents: number;
  signed_total_incl_vat_cents: number;
  sent: boolean;
  received: boolean;
  delivery_channel: string | null;
  delivery_status: string | null;
  fiscal_locked: boolean;
  edit_fields: string[];
};

export type InvoiceTab = { cle: string | null; libelle: string; nombre: number };

export type InvoiceList = Shell & {
  colonnes: Columns;
  lignes: InvoiceRow[];
  filtres: { status: string | null; q: string | null };
  onglets: InvoiceTab[];
  total: number;
  plafond: number;
  truncated: boolean;
  totaux: { ht_cents: number; ttc_cents: number; issued_ttc_cents: number };
  aucune: boolean;
};

export type InvoiceInputRow = {
  id?: number | null;
  kind: "item" | "section" | "advance";
  description: string;
  quantity: string;
  unit_price_euros: string;
  vat_rate: string;
  advance_revenue_id?: string | null;
  _destroy?: boolean;
};

export type InvoiceValues = {
  title: string;
  structure_id: string | null;
  contact_id: string | null;
  contact: string | null;
  pole_id: string | null;
  issue_date: string | null;
  due_date: string | null;
  buyer_reference: string;
  note: string;
  prices_include_vat: boolean;
  revenue_id: string | null;
  revenue: string | null;
  lignes: InvoiceInputRow[];
};

export type Buyer = {
  id: number;
  nom: string;
  vat_number: string;
  email: string;
  street: string;
  postal_code: string;
  city: string;
  country: string;
  organisation_name: string;
  first_name: string;
  last_name: string;
  complete_address: boolean;
  address_required: boolean;
};

export type Actions = {
  update: boolean;
  destroy: boolean;
  issue: boolean;
  credit_note: boolean;
  duplicate: boolean;
  mark_sent: boolean;
  unmark_sent: boolean;
  deliver: boolean;
  refresh_delivery: boolean;
};

export type InvoiceRecord = {
  id: number;
  kind: "invoice" | "credit_note";
  status: "draft" | "issued";
  number: number | null;
  reference: string | null;
  label: string;
  title: string;
  issue_date: string | null;
  due_date: string | null;
  buyer_reference: string | null;
  note: string | null;
  prices_include_vat: boolean;
  amount_excl_vat_cents: number;
  vat_cents: number;
  total_incl_vat_cents: number;
  sent_at: string | null;
  delivery_channel: string | null;
  delivery_address: string | null;
  delivery_status: string | null;
  deliveries: { channel?: string; address?: string; status?: string; failure?: { message?: string } | null }[] | null;
  delivery_error: string | null;
  structured_communication: string | null;
  buyer: { name: string; vat_number: string; street: string; postal_code: string; city: string; country: string; email: string };
  vat_breakdown: { rate: string; base_cents: number; vat_cents: number }[];
  lines: { id: number; kind: string; description: string; quantity: string; unit_price_cents: number; vat_rate: string; amount_excl_vat_cents: number }[];
  issue_blockers: string[];
  send_blockers: string[];
  structure: { id: number; name: string } | null;
  pole: { id: number; name: string } | null;
  contact: { id: number; name: string } | null;
  revenue: { id: number; name: string; received: boolean; url: string } | null;
  credited_invoice: { id: number; label: string } | null;
  credit_notes: { id: number; label: string; status: string; total_incl_vat_cents: number }[];
  creditable_cents: number | null;
  issue_blocker_codes: string[];
  send_blocker_codes: string[];
  sent_by: { id: number; name: string } | null;
  delivery_checked_at: string | null;
  direct_email: boolean;
  pdf_path: string;
  fiscal_locked: boolean;
  edit_fields: string[];
  actions: Actions;
  valeurs: InvoiceValues;
  purchaser: Buyer | null;
};

export type InvoiceForm = {
  structures: Option[];
  poles: Option[];
  rate: Option[];
  default_rate: string;
  valeurs: InvoiceValues;
  purchaser: Buyer | null;
};

export type Deposit = {
  id: number;
  name: string;
  date: string | null;
  total_incl_vat_cents: number;
  lines: { kind: string; description: string; quantity: number | string; unit_price_cents: number; vat_rate: string; advance_revenue_id: number }[];
};

function path(params: URLSearchParams) {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year", "status", "q"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/invoices${q ? `?${q}` : ""}`;
}

export function useInvoices(params: URLSearchParams, active: boolean) {
  const c = path(params);
  return useQuery<InvoiceList>({
    queryKey: ["administratif", "factures", c],
    queryFn: ({ signal }) => api<{ administration_invoices: InvoiceList }>(c, { signal }).then((r) => r.administration_invoices),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useInvoice(id: number | null) {
  return useQuery<InvoiceRecord>({
    queryKey: ["administratif", "facture", id],
    queryFn: ({ signal }) => api<{ facture: InvoiceRecord }>(`/my/administration/invoices/${id}`, { signal }).then((r) => r.facture),
    enabled: id !== null,
  });
}

export function useInvoiceForm(source: { recette?: string | null; duplicate?: string | null }, active: boolean) {
  const p = new URLSearchParams();
  if (source.recette) p.set("revenue", source.recette);
  if (source.duplicate) p.set("duplicate", source.duplicate);
  const q = p.toString();
  return useQuery<InvoiceForm>({
    queryKey: ["administratif", "facture-formulaire", q],
    queryFn: ({ signal }) => api<{ formulaire: InvoiceForm }>(`/my/administration/invoices/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.formulaire),
    enabled: active,
    gcTime: 0,
  });
}

export function readBuyer(id: string, signal?: AbortSignal) {
  return api<{ purchaser: Buyer }>(`/my/administration/invoices/buyers/${id}`, { signal }).then((r) => r.purchaser);
}

export function readDeposits(contactId: string, includesVat: boolean, invoiceId: number | null, signal?: AbortSignal) {
  const p = new URLSearchParams({ contact_id: contactId, prices_include_vat: String(includesVat) });
  if (invoiceId) p.set("invoice_id", String(invoiceId));
  return api<{ advances: Deposit[] }>(`/my/administration/invoices/deposits?${p}`, { signal }).then((r) => r.advances);
}

export function saveInvoiceField(id: number, field: string, value: string | string[]) {
  return api<{ ligne: InvoiceRow }>(`/my/administration/invoices/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.ligne);
}

export function saveInvoice(id: number | null, body: Record<string, unknown>) {
  return api<{ sales_invoice: { id: number } }>(id ? `/my/administration/invoices/${id}` : "/my/administration/invoices", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.sales_invoice);
}

export function deleteInvoice(id: number) {
  return api<void>(`/my/administration/invoices/${id}`, { method: "DELETE" });
}

// Les gestes d'argent : chacun renvoie la facture touchée (la note de crédit
// et le duplicata, la nouvelle).
export type InvoiceAction = "issue" | "send" | "mark-sent" | "unmark-sent" | "refresh-delivery" | "credit-note" | "duplicate";

export function invoiceAction(id: number, action: InvoiceAction, body?: Record<string, unknown>) {
  return api<{ sales_invoice: { id: number } }>(`/my/administration/invoices/${id}/${action}`, { method: "POST", body: body ?? {} }).then((r) => r.sales_invoice);
}

// ── Le message des factures envoyées par courriel ────────────────────────────

export type EmailTemplate = { id: number; subject: string; body: string; updated_at: string };
export type TemplateScope = { id: number; nom: string; modele: EmailTemplate | null };

export type TemplateList = Shell & {
  structures: (TemplateScope & { poles: TemplateScope[] })[];
  defaut: { subject: string; body: string };
  variables: string[];
};

export type Preview = { subject: string; html: string; facture: string | null };

export type TemplateRecord = { structure_id: number; pole_id: number | null; own: boolean; subject: string; body: string; apercu: Preview };

export function useTemplates(params: URLSearchParams, active: boolean) {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return useQuery<TemplateList>({
    queryKey: ["administratif", "modeles-factures", q],
    queryFn: ({ signal }) =>
      api<{ administration_invoice_templates: TemplateList }>(`/my/administration/invoice-templates${q ? `?${q}` : ""}`, { signal }).then((r) => r.administration_invoice_templates),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useTemplate(structure: number | null, pole: number | null) {
  const p = new URLSearchParams({ structure_id: String(structure) });
  if (pole) p.set("pole_id", String(pole));
  return useQuery<TemplateRecord>({
    queryKey: ["administratif", "modele-facture", structure, pole],
    queryFn: ({ signal }) => api<{ modele: TemplateRecord }>(`/my/administration/invoice-templates/template?${p}`, { signal }).then((r) => r.modele),
    enabled: structure !== null,
    gcTime: 0,
  });
}

export function templatePreview(structure: number, pole: number | null, subject: string, body: string) {
  return api<{ apercu: Preview }>("/my/administration/invoice-templates/preview", { method: "POST", body: { structure_id: structure, pole_id: pole, subject, body } }).then((r) => r.apercu);
}

export function saveTemplate(structure: number, pole: number | null, subject: string, body: string) {
  return api<{ modele: EmailTemplate }>("/my/administration/invoice-templates", { method: "PUT", body: { structure_id: structure, pole_id: pole, subject, body } }).then((r) => r.modele);
}

export function resetTemplate(structure: number, pole: number | null) {
  return api<void>("/my/administration/invoice-templates", { method: "DELETE", body: { structure_id: structure, pole_id: pole } });
}

// Le texte d'un refus : le message du serveur (prise d'identité, accès), sinon
// les messages de l'écriture, sinon la phrase par défaut.
export function refusalText(e: unknown, defaultValue?: string): string {
  if (e instanceof ApiError) {
    const body = (e.details as { error?: { message?: string } }).error;
    if (body?.message) return body.message;
    if (e.code === "screen_only") return "Ce geste se fait depuis l'écran, pas avec un jeton.";
    if (e.code === "issued_invoice_frozen") return "Une facture émise ne se modifie plus : crée une note de crédit.";
  }
  return refusalMessage(refusalOf(e), defaultValue);
}

