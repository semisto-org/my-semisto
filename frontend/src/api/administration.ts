import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api, ApiError } from "./client";

// L'accueil d'Administratif (GET /my/administration/home), réservé à la
// lentille `administratio` (403 `insufficient_scope` sans elle). Les types
// suivent l'entrée OpenAPI de la même route. Les liens (`url`) mènent à
// l'écran v2 quand il existe, sinon à l'écran v1, la structure et l'exercice
// avec.

export type BarEntry = { key: string; label: string; url: string; badge?: number | null };
export type BarGroup = { key: string; label: string; entries: BarEntry[] };

export type Bar = {
  home: BarEntry;
  groups: BarGroup[];
  settings: BarEntry[];
};

export type AdministrationContext = {
  structures: { id: number; name: string }[];
  structure: { id: number; name: string } | null;
  // null : tous les exercices.
  fiscal_year: number | null;
  fiscal_years: { year: number; closing: boolean }[];
  admin: boolean;
};

export type Indicator = { cents: number; gap: number | null; series: number[] };

export type PendingRecord = {
  id: number;
  label: string;
  detail: string | null;
  being_processed: boolean;
  due_date: string;
  days_overdue: number | null;
  amount_cents: number;
  url: string;
};

export type PendingBlock = {
  title: string;
  empty: string;
  total_cents: number;
  number: number;
  being_processed: number;
  overdue: number;
  overdue_cents: number;
  url: string;
  other: number;
  records: PendingRecord[];
};

export type ToProcessRow = {
  key: string;
  label: string;
  hint: string | null;
  tone: "urgent" | "a_faire" | "association";
  number: number;
  amount_cents: number | null;
  url: string;
};

export type DueDate = { key: string; date: string; title: string; detail: string | null; days: number; url: string };

export type RecentRecord = { id: number; label: string | null; date: string | null; detail: string | null; amount_cents: number; url: string };

export type AdministrationHome = {
  context: AdministrationContext;
  bar: Bar;
  period: {
    label: string;
    year: number;
    quarter: { key: string; label: string } | null;
    active: "exercice" | "trimestre";
  };
  indicators: {
    compared_year: number;
    revenues: Indicator;
    expenses: Indicator;
    result: { cents: number; shared_pot_cents: number; series: number[] };
    cash_register: { cents: number; until: string | null; series: number[]; url: string };
  };
  empty: boolean;
  on_hold: { to_pay: PendingBlock; to_collect: PendingBlock } | null;
  to_process: { total: number; rows: ToProcessRow[] } | null;
  due_dates: DueDate[];
  recent: {
    revenues: { url: string; records: RecentRecord[] };
    expenses: { url: string; records: RecentRecord[] };
  } | null;
};

// Ce que l'adresse de l'écran choisit : la structure, l'exercice (« tous » ou
// une année ; absent, celui que la session retient) et le trimestre en cours.
export type AdministrationChoice = { structure_id?: string | null; fiscal_year?: string | null; period?: string | null };

export function homeQuery(choice: AdministrationChoice): string {
  const params = new URLSearchParams();
  for (const [name, value] of Object.entries({ structure_id: choice.structure_id, fiscal_year: choice.fiscal_year, period: choice.period })) if (value) params.set(name, value);
  const q = params.toString();
  return `/my/administration/home${q ? `?${q}` : ""}`;
}

export function useAdministrationHome(choice: AdministrationChoice, active: boolean) {
  return useQuery<AdministrationHome>({
    queryKey: ["administratif", "accueil", choice.structure_id ?? null, choice.fiscal_year ?? null, choice.period ?? null],
    queryFn: ({ signal }) => api<{ administration_home: AdministrationHome }>(homeQuery(choice), { signal }).then((r) => r.administration_home),
    enabled: active,
    // Changer d'exercice garde l'écran en place pendant la lecture.
    placeholderData: keepPreviousData,
  });
}

// The thousands separator is a full no-break space: Intl's narrow one (U+202F)
// all but vanishes in Lato Black, so « 1 523,29 € » read « 1523,29 € » (audit design, lot 6).
export function euros(cents: number): string {
  return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100).replace(/\u202f/g, "\u00a0");
}

// ── Les tableaux : colonnes choisies par personne ────────────────────────────

export type Columns = {
  table: string;
  order: string[];
  hidden: string[];
  required: string[];
  default: boolean;
  labels: Record<string, string>;
};

// PATCH (l'ordre complet et les masquées) ou DELETE (retour au défaut).
export function saveColumns(table: string, choice: { order: string[]; hidden: string[] } | null) {
  return api<{ columns: Columns }>(`/my/administration/columns/${table}`, {
    method: choice ? "PATCH" : "DELETE",
    body: choice ? { order: choice.order, hidden: choice.hidden } : undefined,
  }).then((r) => r.columns);
}

// ── Les dépenses (GET /my/administration/expenses et /depenses/:id) ───────────

export type Option = { key: string; label: string };

export type ExpenseRow = {
  id: number;
  date: string | null;
  number: string | null;
  allocation: boolean;
  supplier: { name: string; url: string } | null;
  species: boolean;
  name: string | null;
  category: string | null;
  poles: { id: number; name: string; color: string }[];
  project: string[];
  amount_excl_vat: number;
  vat_rate: string;
  multi_rate: boolean;
  // Une pièce d'un exercice clôturé : l'exercice et les champs qui y restent libres.
  closing: ClosedFiscalYear | null;
  status: { key: string; label: string };
  payment_date: string | null;
  payment_type: string;
  record: { state: "present" | "manquant" | "interne" | "attendu"; number: number; url: string | null; title?: string };
  reconciliations: number;
  accounts: Account[];
  total_incl_vat: number;
  // Les valeurs brutes que les cellules éditables rouvrent.
  field_values: {
    name: string;
    category: string;
    invoice_date: string | null;
    payment_date: string | null;
    supplier_contact_id: string | null;
    pole_ids: string[];
    project_id: string | null;
    several_projects: boolean;
    amount_excl_vat: string;
    total_incl_vat: string;
    vat_rate: string;
    status: string;
    payment_type: string;
  };
};

// Un compte de trésorerie et son logo (v1 `compte_logo`) : une clé connue
// (stripe, triodos, caisse…) ou des lettres sur un fond.
export type Account = { id: number; name: string; logo: string; background: string | null; letters: string | null };

export type JournalEvent = {
  id: number;
  action: string;
  label: string;
  at_time: string;
  who: string;
  source: string;
  changes: { field: string; before: string; after: string }[];
  reason: string | null;
  documents: { name: string; url: string | null }[];
};

// Les filtres de la v1, communs aux Dépenses et aux Recettes (mêmes paramètres).
export type RecordFilters = {
  status: string | null;
  q: string | null;
  quarter: string | null;
  pole_id: string | null;
  project_id: string | null;
  // Le projet retenu, pour le libellé du champ (la liste se cherche).
  project: Option | null;
  min_amount: number | null;
  max_amount: number | null;
  receipt: string | null;
  without_receipt: number;
  active: boolean;
  // projets_ventiles : le filtre « Projet ventilé » a lieu d'être.
  options: { quarters: Option[]; poles: Option[]; allocated_projects: boolean };
};

// Une liste de pièces (dépenses, recettes) : filtres, onglets comptés dans le
// filtre, colonnes de la personne, rangées, totaux sur tout le filtre.
export type RecordList<L> = Pick<AdministrationHome, "context" | "bar"> & {
  filters: RecordFilters;
  tabs: { key: string | null; label: string; number: number }[];
  columns: Columns;
  rows: L[];
  total: number;
  cap: number;
  truncated: boolean;
  totals: { amount_excl_vat: number; total_incl_vat: number };
  none: boolean;
};

// Ce que la colonne Pièce d'une rangée sait : le justificatif et les mouvements rapprochés.
export type RowReceipt = {
  record: { state: "present" | "manquant" | "interne" | "attendu"; number: number; url: string | null; title?: string };
  reconciliations: number;
  accounts: Account[];
};

export type ExpenseList = RecordList<ExpenseRow> & {
  peppol_a_traiter: number;
  links: { news_item: string; peppol: string };
};

export type ExpenseRecord = {
  id: number;
  number: string | null;
  status: { key: string; label: string };
  supplier: { name: string; url: string } | null;
  species: boolean;
  label: string | null;
  ttc_cents: number;
  ht_cents: number;
  vat_cents: number;
  rate: string;
  rows: { label: string | null; rate: string; ht_cents: number }[];
  invoice_date: string | null;
  payment_date: string | null;
  category: string | null;
  poles: { id: number; name: string; color: string }[];
  structure: string | null;
  allocation: { project: string | null; amount_cents: number }[];
  receipts: { id: number; name: string; url: string; type?: string }[];
  receipt_required: boolean;
  transactions: { id: number; date: string | null; account: string | null; label: string | null; amount_cents: number; url: string }[];
  settled: boolean;
  accounts: Account[];
  locked: boolean;
  deletion: { possible: boolean; reason_required: boolean; refusal: string | null };
  journal: JournalEvent[];
  links: { page: string; edit: string; duplicate: string };
};

// Les paramètres de l'écran, ceux de la v1, tels qu'ils sont dans l'adresse
// (sans `piece`, qui n'ouvre que le tiroir).
export const EXPENSE_FILTERS = ["structure_id", "fiscal_year", "status", "q", "quarter", "pole_id", "project_id", "amount_min", "amount_max", "receipt"] as const;

export function expenseQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of EXPENSE_FILTERS) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/expenses${q ? `?${q}` : ""}`;
}

export function useExpenses(params: URLSearchParams, active: boolean) {
  const path = expenseQuery(params);
  return useQuery<ExpenseList>({
    queryKey: ["administratif", "depenses", path],
    queryFn: ({ signal }) => api<{ administration_expenses: ExpenseList }>(path, { signal }).then((r) => r.administration_expenses),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// Le verrou d'une pièce d'un exercice clôturé (v1 : « Exercice X clôturé »).
export type ClosedFiscalYear = { fiscal_year: string; free: string[] };

// ── La mémoire des filtres (GET/PUT /my/administration/filters/:liste) ───────
// Même mémoire que les listes v1 (la session, par hub et par liste).

export type RememberedList = "expenses" | "revenues";

export function readRetainedFilters(list: RememberedList, signal?: AbortSignal) {
  return api<{ filters?: Record<string, string> }>(`/my/administration/filters/${list}`, { signal }).then((r) => r.filters ?? {});
}

export function retainFilters(list: RememberedList, filters: Record<string, string>) {
  return api<{ filters?: Record<string, string> }>(`/my/administration/filters/${list}`, { method: "PUT", body: { filters: filters }, keepalive: true });
}

export function useExpense(id: number | null) {
  return useQuery<ExpenseRecord>({
    queryKey: ["administratif", "depense", id],
    queryFn: ({ signal }) => api<{ expense: ExpenseRecord }>(`/my/administration/expenses/${id}`, { signal }).then((r) => r.expense),
    enabled: id !== null,
  });
}

// ── Les fournisseurs (GET /my/administration/suppliers, /:id, /by-name) ───

export type SupplierRow = {
  // La clé de la rangée : « c<id> » pour un contact, « n:<nom> » pour un nom tapé.
  key: string;
  contact_id: number | null;
  name: string;
  role: Option;
  records: number;
  expenses: number;
  expenses_count: number;
  revenues: number;
  revenues_count: number;
  to_pay: number;
  latest: string | null;
  member: { state: "en_ordre" | "echue"; until_date: string | null } | null;
  semos: number | null;
  vat_number: string | null;
  email: string | null;
  city: string | null;
  page: string | null;
};

export type SupplierList = Pick<AdministrationHome, "context" | "bar"> & {
  filters: {
    q: string | null;
    roles: string[];
    sort_order: string | null;
    direction: "asc" | "desc" | null;
    active: boolean;
    options: { roles: Option[]; sorts: Option[] };
  };
  columns: Columns;
  rows: SupplierRow[];
  total: number;
  cap: number;
  truncated: boolean;
  totals: { expenses: number; revenues: number; to_pay: number };
  none: boolean;
};

export type SupplierRecord = {
  contact_id: number | null;
  name: string;
  role: Option;
  first_record: string | null;
  last_record: string | null;
  figures: {
    expenses_incl_vat: number;
    expenses_excl_vat: number;
    expenses_count: number;
    revenues_incl_vat: number;
    revenues_excl_vat: number;
    revenues_count: number;
    to_pay: number;
    to_pay_count: number;
    to_collect: number;
    without_receipt: number;
  };
  billing: { vat_number: string | null; email: string | null; phone: string | null; address: string | null } | null;
  // Les valeurs de la fiche de facturation (un contact du hub), pour « Modifier ».
  contact: ({ kind: string } & Record<ContactField, string | null>) | null;
  // Toutes les pièces (100 de chaque sorte au plus, comme la page v1), la plus récente d'abord.
  records: { type: "depense" | "recette"; id: number; date: string | null; label: string | null; amount_cents: number; url: string }[];
  records_total: { expenses: number; revenues: number };
  // Par année, ou par trimestre quand un exercice est choisi (`periode` vaut alors « T1 »…).
  by_period: {
    mode: "annee" | "trimestre";
    year: number | null;
    rows: PeriodSupplier[];
    total: { expenses_excl_vat: number; expenses_vat: number; expenses_incl_vat: number; revenues_incl_vat: number; records: number } | null;
  };
  // HTVA ; une dépense sur plusieurs pôles s'y partage à parts égales.
  breakdown: { by_pole: PartSupplier[]; by_category: PartSupplier[] };
  transactions: { to_reconcile: TransactionSupplier; reconciled: TransactionSupplier };
  // Les années où le fournisseur a au moins une pièce, la plus récente d'abord.
  years: number[];
  links: { page: string | null; expenses: string; revenues: string; to_pay: string; without_receipt: string };
};

export type PeriodSupplier = {
  period: string;
  year: number | null;
  expenses_excl_vat: number;
  expenses_vat: number;
  expenses_incl_vat: number;
  expenses_count: number;
  revenues_incl_vat: number;
  revenues_count: number;
};
export type PartSupplier = { pole_id?: number | null; color?: string; label: string; cents: number; nb: number };
export type TransactionSupplier = {
  total: number;
  rows: { id: number; date: string | null; counterpart: string | null; label: string | null; account: string | null; amount_cents: number; url: string }[];
};

// Les paramètres de l'écran, ceux de la v1 (`roles[]` à choix multiple), sans
// `contact` ni `nom`, qui n'ouvrent que le tiroir.
export const SUPPLIER_FILTERS = ["structure_id", "fiscal_year", "q", "sort", "direction"] as const;

export function supplierQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of SUPPLIER_FILTERS) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  for (const r of params.getAll("roles[]")) p.append("roles[]", r);
  const q = p.toString();
  return `/my/administration/suppliers${q ? `?${q}` : ""}`;
}

export function useSuppliers(params: URLSearchParams, active: boolean) {
  const path = supplierQuery(params);
  return useQuery<SupplierList>({
    queryKey: ["administratif", "fournisseurs", path],
    queryFn: ({ signal }) => api<{ administration_suppliers: SupplierList }>(path, { signal }).then((r) => r.administration_suppliers),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// La fiche de facturation d'un contact, comme la v1 (`InvoiceBuyersController::FIELDS`).
export const CONTACT_FIELDS = ["organisation_name", "first_name", "last_name", "vat_number", "email", "street", "postal_code", "city", "country"] as const;
export type ContactField = (typeof CONTACT_FIELDS)[number];

export function editSupplier(id: number, fields: Partial<Record<ContactField, string>>) {
  return api<{ supplier: SupplierRecord }>(`/my/administration/suppliers/${id}`, { method: "PATCH", body: { contact: fields } }).then((r) => r.supplier);
}

// Le tiroir : un contact (`contact`) ou un nom tapé (`nom`), sur l'exercice de l'écran.
export function useSupplier(choice: { contact: number | null; name: string | null }, params: URLSearchParams) {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  if (choice.contact === null && choice.name) p.set("name", choice.name);
  const q = p.toString();
  const path = `/my/administration/suppliers/${choice.contact ?? "by-name"}${q ? `?${q}` : ""}`;
  return useQuery<SupplierRecord>({
    queryKey: ["administratif", "fournisseur", path],
    queryFn: ({ signal }) => api<{ supplier: SupplierRecord }>(path, { signal }).then((r) => r.supplier),
    enabled: choice.contact !== null || !!choice.name,
  });
}

// ── L'édition (cellule, formulaire du tiroir, suppression) ───────────────────

// Une écriture refusée : `fiscal_year_closed` (exercice clôturé) ou `invalid`,
// avec les messages, et pour une cellule le champ.
export type Refusal = { code: string; messages: string[]; field?: string | null; fields?: Record<string, string[]> };

export function refusalOf(e: unknown): Refusal {
  if (e instanceof ApiError) {
    const body = (e.details as { error?: Partial<Refusal> }).error ?? {};
    return { code: e.code, messages: body.messages ?? [], field: body.field ?? null, fields: body.fields ?? {} };
  }
  return { code: "reseau", messages: [] };
}

export const CLOSING_FISCAL_YEAR = "Cet exercice est clôturé : la pièce ne se modifie plus. Passe la correction dans l'exercice ouvert.";

export function refusalMessage(r: Refusal, defaultValue = "L'enregistrement n'a pas abouti. Réessaie."): string {
  if (r.code === "fiscal_year_closed") return CLOSING_FISCAL_YEAR;
  if (r.code === "not_found") return "Cet élément n'existe plus ou n'est pas de ce hub.";
  return r.messages.length ? r.messages.join(" ") : defaultValue;
}

export function saveField(id: number, field: string, value: string | string[]) {
  return api<{ row: ExpenseRow }>(`/my/administration/expenses/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.row);
}

export type ExpenseOptions = {
  structures: Option[];
  statuses: Option[];
  rate: Option[];
  zones: Option[];
  reverse_charge_rate: Option[];
  kinds: Option[];
  types: Option[];
  payments: Option[];
  categories: string[];
  poles: (Option & { color: string })[];
};

export type InputRow = { id?: number | null; label: string; amount_euros: string; vat_rate: string; _destroy?: boolean };
// `projet` : le nom du projet choisi, pour le champ cherché (absent sur une ligne neuve).
export type InputAllocation = { id?: number | null; project_id: string; project?: string | null; amount_euros: string; note: string; budget_line_id?: string | null; budget_line_settled?: boolean; _destroy?: boolean };

export type ExpenseValues = {
  id: number | null;
  name: string;
  structure_id: string;
  status: string;
  supplier: string;
  supplier_contact_id: string;
  supplier_contact: string | null;
  vat_included: boolean;
  amount_euros: string;
  vat_rate: string;
  billing_zone: string;
  eu_vat_rate: string;
  supply_nature: string;
  expense_type: string;
  category: string;
  pole_ids: string[];
  payment_type: string;
  invoice_date: string | null;
  payment_date: string | null;
  reimbursed: boolean;
  notes: string;
  notes_html: string;
  // Faux : des notes que l'éditeur ne sait pas garder (vidéo, cadre intégré) ; elles restent telles quelles.
  notes_editable?: boolean;
  lines: InputRow[];
  allocations: InputAllocation[];
  receipts: { id: number; name: string }[];
  locked: boolean;
};

export type ExpenseForm = { field_values: ExpenseValues; options: ExpenseOptions };

// `id` : Modifier ; `dupliquer` : la copie ; ni l'un ni l'autre : une pièce neuve
// (et les listes que les cellules éditables proposent).
// `depuis` : l'id d'un mouvement (Rapprochement : « Créer la dépense depuis ce
// mouvement ») ; la pièce neuve part de ses libellés, de ses dates et de son TTC.
export function useExpenseForm({
  id = null,
  duplicate = null,
  since: from = null,
  active = true,
}: { id?: number | null; duplicate?: number | null; since?: number | null; active?: boolean } = {}) {
  const p = new URLSearchParams();
  if (id) p.set("id", String(id));
  if (duplicate) p.set("duplicate", String(duplicate));
  if (from && !id && !duplicate) p.set("from_transaction", String(from));
  const q = p.toString();
  return useQuery<ExpenseForm>({
    queryKey: ["administratif", "formulaire-depense", id, duplicate, from],
    queryFn: ({ signal }) => api<{ form: ExpenseForm }>(`/my/administration/expenses/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.form),
    enabled: active,
    staleTime: id ? 0 : 60_000,
  });
}

export function saveExpense(id: number | null, body: Record<string, unknown>) {
  return api<{ expense: ExpenseRecord }>(id ? `/my/administration/expenses/${id}` : "/my/administration/expenses", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.expense);
}

export function deleteExpense(id: number, reason: string) {
  return api<void>(`/my/administration/expenses/${id}`, { method: "DELETE", body: reason ? { reason: reason } : {} });
}

export function removeReceipt(id: number, attachmentId: number) {
  return api<{ expense: ExpenseRecord }>(`/my/administration/expenses/${id}/receipts/${attachmentId}`, { method: "DELETE" }).then((r) => r.expense);
}

// ── Les Recettes (sur le patron des Dépenses) ────────────────────────────────

export type RevenueRow = RowReceipt & {
  id: number;
  date: string | null;
  number: string | null;
  allocation: boolean;
  pole: { id: number; name: string; color: string } | null;
  amount_excl_vat: number;
  category: string | null;
  name: string | null;
  // Le client, dont la fiche s'ouvre (v1 « fournisseur »).
  client: { name: string; url: string } | null;
  species: boolean;
  project: string[];
  vat_rate: string;
  multi_rate: boolean;
  closing: ClosedFiscalYear | null;
  status: { key: string; label: string };
  received_at: string | null;
  payment_method: string;
  total_incl_vat: number;
  // La part reversée au fonctionnement de l'ASBL, en cents.
  contribution: number | null;
  field_values: {
    name: string;
    category: string;
    date: string | null;
    received_at: string | null;
    contact_id: string | null;
    pole_id: string | null;
    project_id: string | null;
    several_projects: boolean;
    amount_excl_vat: string;
    total_incl_vat: string;
    vat_rate: string;
    status: string;
    payment_method: string;
  };
};

export type RevenueList = RecordList<RevenueRow> & { links: { news_item: string } };

export type RevenueRecord = {
  id: number;
  number: string | null;
  status: { key: string; label: string };
  client: { name: string; url: string } | null;
  species: boolean;
  label: string | null;
  ttc_cents: number;
  ht_cents: number;
  vat_cents: number;
  rate: string;
  contribution_cents: number | null;
  // Sa facture de vente et son envoi (Peppol, email…), ou de quoi l'émettre.
  invoice: { label: string; url: string; credit_note: boolean; sending: { channel: string | null; status: { key: string; label: string } | null } | null } | null;
  issue_invoice: string | null;
  peppol: boolean;
  rows: { label: string | null; rate: string; ht_cents: number }[];
  date: string | null;
  collection_date: string | null;
  collection_mode: string;
  category: string | null;
  section: string | null;
  pole: { id: number; name: string; color: string } | null;
  structure: string | null;
  registrations: boolean;
  allocation: { project: string | null; amount_cents: number }[];
  receipts: { id: number; name: string; url: string; type?: string }[];
  receipt_required: boolean;
  origine_interne: string | null;
  transactions: ExpenseRecord["transactions"];
  settled: boolean;
  accounts: Account[];
  locked: boolean;
  deletion: { possible: boolean; reason_required: boolean; refusal: string | null };
  journal: JournalEvent[];
  links: { page: string; duplicate_invoice: string | null };
};

export function revenueQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of EXPENSE_FILTERS) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/revenues${q ? `?${q}` : ""}`;
}

export function useRevenues(params: URLSearchParams, active: boolean) {
  const path = revenueQuery(params);
  return useQuery<RevenueList>({
    queryKey: ["administratif", "recettes", path],
    queryFn: ({ signal }) => api<{ administration_revenues: RevenueList }>(path, { signal }).then((r) => r.administration_revenues),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useRevenue(id: number | null) {
  return useQuery<RevenueRecord>({
    queryKey: ["administratif", "recette", id],
    queryFn: ({ signal }) => api<{ revenue: RevenueRecord }>(`/my/administration/revenues/${id}`, { signal }).then((r) => r.revenue),
    enabled: id !== null,
  });
}

export function saveRevenueField(id: number, field: string, value: string | string[]) {
  return api<{ row: RevenueRow }>(`/my/administration/revenues/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.row);
}

export type RevenueOptions = {
  structures: Option[];
  statuses: Option[];
  rate: Option[];
  sections: Option[];
  collections: Option[];
  categories: string[];
  poles: (Option & { color: string })[];
};

export type RevenueValues = {
  id: number | null;
  name: string;
  structure_id: string;
  status: string;
  contact_id: string;
  contact: string | null;
  category: string;
  legal_rubric: string;
  vat_included: boolean;
  amount_euros: string;
  vat_rate: string;
  pole_id: string;
  contribution_euros: string;
  registration_income: boolean;
  payment_method: string;
  date: string | null;
  received_at: string | null;
  notes: string;
  notes_html: string;
  // Faux : des notes que l'éditeur ne sait pas garder (vidéo, cadre intégré) ; elles restent telles quelles.
  notes_editable?: boolean;
  lines: InputRow[];
  allocations: InputAllocation[];
  receipts: { id: number; name: string }[];
  locked: boolean;
  peppol: boolean;
};

export type RevenueForm = { field_values: RevenueValues; options: RevenueOptions };

export function useRevenueForm({
  id = null,
  duplicate = null,
  since: from = null,
  active = true,
}: { id?: number | null; duplicate?: number | null; since?: number | null; active?: boolean } = {}) {
  const p = new URLSearchParams();
  if (id) p.set("id", String(id));
  if (duplicate) p.set("duplicate", String(duplicate));
  if (from && !id && !duplicate) p.set("from_transaction", String(from));
  const q = p.toString();
  return useQuery<RevenueForm>({
    queryKey: ["administratif", "formulaire-recette", id, duplicate, from],
    queryFn: ({ signal }) => api<{ form: RevenueForm }>(`/my/administration/revenues/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.form),
    enabled: active,
    staleTime: id ? 0 : 60_000,
  });
}

export function saveRevenue(id: number | null, body: Record<string, unknown>) {
  return api<{ revenue: RevenueRecord }>(id ? `/my/administration/revenues/${id}` : "/my/administration/revenues", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.revenue);
}

export function deleteRevenue(id: number, reason: string) {
  return api<void>(`/my/administration/revenues/${id}`, { method: "DELETE", body: reason ? { reason: reason } : {} });
}

export function removeRevenueReceipt(id: number, attachmentId: number) {
  return api<{ revenue: RevenueRecord }>(`/my/administration/revenues/${id}/receipts/${attachmentId}`, { method: "DELETE" }).then((r) => r.revenue);
}

// ── Les Mouvements (le grand livre) ──────────────────────────────────────────
// La coquille et les colonnes viennent de /my/administration/transactions ; les
// rangées, onglets, totaux, la cellule et les gestes, de l'API du grand livre
// (/administratio/transactions, #76).

export type AccountTransaction = { id: number; name: string; kind: string };

export type TransactionRow = {
  id: number;
  date: string | null;
  // Signé, en cents : positif pour une entrée.
  amount_cents: number;
  counterpart: string | null;
  memo: string | null;
  category: string | null;
  status: "unmatched" | "matched" | "ignored";
  source: string;
  cash_account_id: number;
  reconciled_document_type: string | null;
  reconciled_document_id: number | null;
  direction: "in" | "out";
  source_kind: "bank" | "cash" | "manual";
  cash_account: AccountTransaction | null;
  reconciled_document: { type: string; id: number; name: string | null; url: string | null } | null;
  // Pourquoi la date, le compte et le montant ne bougent pas.
  frozen: "bank" | "cash_piece" | "reconciled" | null;
  fiscal_locked: boolean;
  edit_fields: string[];
  deletable: boolean;
};

type Ledger = {
  transactions: TransactionRow[];
  accounts: AccountTransaction[];
  year: number | null;
  tab: string | null;
  counts_by_tab: Record<string, number>;
  count_all: number;
  totals: { count: number; credit_cents: number; debit_cents: number };
  category_labels: string[];
  cap?: number;
  capped?: boolean;
};

export type TransactionList = Pick<AdministrationHome, "context" | "bar"> & {
  columns: Columns;
  rows: TransactionRow[];
  accounts: AccountTransaction[];
  tabs: { key: string | null; label: string; number: number }[];
  filters: { status: string | null; q: string | null; cash_account_id: string | null; active: boolean };
  totals: Ledger["totals"];
  categories: string[];
  none: boolean;
  cap: number | null;
  truncated: boolean;
};

const TRANSACTION_TABS: [string, string][] = [
  ["to_reconcile", "À rapprocher"],
  ["reconciled", "Rapprochés"],
  ["ignored", "Écartés"],
  ["cash", "Caisse"],
];

// `status` dans l'adresse (comme la v1), `tab` pour l'API du grand livre.
export function useTransactions(params: URLSearchParams, active: boolean) {
  const frame = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) if (params.get(key)) frame.set(key, params.get(key)!);
  const status = TRANSACTION_TABS.some(([c]) => c === params.get("status")) ? params.get("status") : null;
  const q = params.get("q")?.trim() || null;
  const account = params.get("cash_account_id") || null;
  return useQuery<TransactionList>({
    queryKey: ["administratif", "mouvements", frame.toString(), status, q, account],
    queryFn: async ({ signal }) => {
      const c = await api<{ administration_transactions: Pick<TransactionList, "context" | "bar" | "columns"> }>(
        `/my/administration/transactions${frame.toString() ? `?${frame}` : ""}`,
        { signal },
      ).then((r) => r.administration_transactions);
      const p = new URLSearchParams({ all: "true" });
      if (c.context.fiscal_year) p.set("year", String(c.context.fiscal_year));
      if (status) p.set("tab", status);
      if (q) p.set("q", q);
      if (account) p.set("cash_account_id", account);
      const g = await api<Ledger>(`/administratio/transactions?${p}`, { signal });
      return {
        ...c,
        rows: g.transactions,
        accounts: g.accounts,
        tabs: [{ key: null, label: "Tous", number: g.count_all }, ...TRANSACTION_TABS.map(([key, label]) => ({ key: key, label: label, number: g.counts_by_tab[key] ?? 0 }))],
        filters: { status, q, cash_account_id: account, active: Boolean(q || account) },
        totals: g.totals,
        categories: g.category_labels,
        none: g.count_all === 0 && !q && !account,
        cap: g.cap ?? null,
        truncated: Boolean(g.capped),
      };
    },
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export type TransactionRecord = TransactionRow & {
  closed_fiscal_year: string | null;
  journal: JournalEvent[];
  deletion: { possible: boolean; reason_required: boolean; refusal: string | null };
};

export function useTransaction(id: number | null) {
  return useQuery<TransactionRecord>({
    queryKey: ["administratif", "mouvement", id],
    queryFn: ({ signal }) =>
      Promise.all([
        api<{ transaction: TransactionRow }>(`/administratio/transactions/${id}`, { signal }),
        api<{ transaction: Omit<TransactionRecord, keyof TransactionRow> & { id: number } }>(`/my/administration/transactions/${id}`, { signal }),
      ]).then(([l, m]) => ({ ...l.transaction, ...m.transaction })),
    enabled: id !== null,
  });
}

export function saveTransactionField(id: number, field: string, value: string | string[]) {
  return api<{ transaction: TransactionRow }>(`/administratio/transactions/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.transaction);
}

export function createTransaction(body: Record<string, unknown>) {
  return api<{ transaction: { id: number } }>("/administratio/transactions", { method: "POST", body: body }).then((r) => r.transaction);
}

export function editTransaction(id: number, body: Record<string, unknown>) {
  return api<{ transaction: { id: number } }>(`/administratio/transactions/${id}`, { method: "PATCH", body: body }).then((r) => r.transaction);
}

export function deleteTransaction(id: number, reason: string) {
  return api<void>(`/administratio/transactions/${id}`, { method: "DELETE", body: reason ? { reason: reason } : {} });
}

// Écarter (frais bancaires, virement interne…) ou remettre dans la file à rapprocher.
export function dismissTransaction(id: number, dismiss: boolean) {
  return api<unknown>(`/administratio/transactions/${id}/${dismiss ? "ignore" : "restore"}`, { method: "POST" });
}

// Les refus du grand livre, en clair.
export function transactionRefusalMessage(r: Refusal, defaultValue?: string): string {
  if (r.code === "movement_frozen") return "Ce mouvement garde sa date, son compte et son montant (banque, pièce en espèces ou rapprochement).";
  if (r.code === "movement_reconciled") return "Ce mouvement est rapproché d'une pièce : défais d'abord le rapprochement.";
  if (r.code === "cash_piece_movement") return "Ce mouvement est né d'une pièce payée en espèces : il suit sa pièce.";
  if (r.code === "movement_not_ignored") return "Ce mouvement n'est pas écarté.";
  if (r.code === "movement_ignored") return "Ce mouvement est écarté : remets-le en attente avant d'en créer une pièce.";
  if (r.code === "direction_mismatch") return "Ce mouvement va dans l'autre sens : une dépense se crée depuis une sortie, une recette depuis une entrée.";
  return refusalMessage(r, defaultValue);
}

// Les listes cherchées des champs Client, Fournisseur et Projet : une liste de
// données dynamiques se cherche, l'écran ne reçoit que ce qu'on tape.
export type OptionGroup = { label: string | null; options: Option[] };

export function searchContacts(q: string, signal?: AbortSignal): Promise<OptionGroup[]> {
  return api<{ contacts: Option[] }>(`/my/administration/contacts?${new URLSearchParams({ q })}`, { signal }).then((r) => [{ label: null, options: r.contacts }]);
}

// The planned costs still open of an Academy session, for an expense put on it
// (« Cette dépense était-elle prévue ? »); empty for any other project.
export type OpenBudgetLine = {
  id: string;
  label: string;
  planned_cents: number;
  real_cents: number;
  remaining_cents: number;
  supplier: string | null;
  supplier_contact_id: number | null;
};

export function useOpenBudgetLines(projectId: string, expenseId: number | null) {
  return useQuery({
    queryKey: ["administratif", "budget-lines", projectId, expenseId],
    queryFn: ({ signal }) => {
      const params = new URLSearchParams({ project_id: projectId });
      if (expenseId) params.set("expense_id", String(expenseId));
      return api<{ budget_lines: OpenBudgetLine[] }>(`/my/administration/budget_lines?${params}`, { signal }).then((r) => r.budget_lines);
    },
    enabled: projectId !== "",
  });
}

// Créer une organisation à la volée depuis un champ Client ou Fournisseur.
export function createContact(label: string): Promise<Option> {
  return api<{ contact: Option }>("/my/administration/contacts", { method: "POST", body: { label } }).then((r) => r.contact);
}

// `ventiles` : les seuls projets déjà ventilés sur les dépenses ou les recettes
// (le filtre « Projet ventilé »).
export function searchProjects(q: string, signal?: AbortSignal, allocated?: "depenses" | "recettes"): Promise<OptionGroup[]> {
  const params = new URLSearchParams({ q });
  if (allocated) params.set("allocated", allocated);
  return api<{ groups: OptionGroup[] }>(`/my/administration/projects?${params}`, { signal }).then((r) => r.groups);
}

// ── Le Rapprochement ─────────────────────────────────────────────────────────
// La coquille vient de /my/administration/reconciliation ; la file, ses
// propositions notées, les vues écartés et rapprochés et la recherche, de
// /administratio/reconciliation (A6) ; les gestes, de /administratio/transactions/:id/….

export type ReconciliationView = "to_process" | "ignored" | "reconciled";

export type ReconciliationProposal = {
  kind: "expense" | "revenue" | "km" | "payment" | "vat_declaration";
  id: number;
  title: string;
  date: string | null;
  counterparty: string | null;
  reference?: string | null;
  status: string | null;
  amount_cents: number;
  // Montant de la pièce moins celui du mouvement.
  amount_gap_cents: number;
  level?: "sur" | "probable" | "faible";
  reasons?: string[];
  warnings?: string[];
  obvious?: boolean;
  settled?: boolean;
  url: string | null;
  action: { method: "POST"; path: string; params: Record<string, string | number> };
};

export type TransactionToReconcile = {
  id: number;
  date: string;
  amount_cents: number;
  counterpart: string | null;
  memo: string | null;
  status: string;
  direction: "in" | "out";
  cash_account: AccountTransaction | null;
  fiscal_locked: boolean;
  ready?: boolean;
  hint?: { level: "sur" | "piste" | "faible" | "aucune"; leads: number };
  create_document?: "expense" | "revenue";
  proposals?: ReconciliationProposal[];
  reconciled_document?: { type: string; id: number; name: string | null; url: string | null } | null;
};

export type FileReconciliation = Pick<AdministrationHome, "context" | "bar"> & {
  view: ReconciliationView;
  counts: { to_process: number; ignored: number; reconciled: number };
  total_open_cents: number;
  months: string[];
  accounts: AccountTransaction[];
  filtered: boolean;
  ready_count?: number;
  total_count: number;
  page: number;
  pages: number;
  movements: TransactionToReconcile[];
};

export const reconciliationView = (status: string | null): ReconciliationView => (status === "ignored" || status === "reconciled" ? status : "to_process");

// `status` dans l'adresse (rien : à traiter ; ignored, reconciled), comme les
// onglets des autres écrans ; les filtres q, compte, sens, mois ; la page.
export function useReconciliation(params: URLSearchParams, active: boolean) {
  const frame = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) if (params.get(key)) frame.set(key, params.get(key)!);
  const view = reconciliationView(params.get("status"));
  const filters = new URLSearchParams({ view: view });
  for (const [address, api] of [["q", "q"], ["account", "account_id"], ["direction", "direction"], ["month", "month"], ["page", "page"]] as const) {
    const v = params.get(address)?.trim();
    if (v) filters.set(api, v);
  }
  return useQuery<FileReconciliation>({
    queryKey: ["administratif", "rapprochement", frame.toString(), filters.toString()],
    queryFn: async ({ signal }) => {
      const c = await api<{ administration_reconciliation: Pick<FileReconciliation, "context" | "bar"> }>(
        `/my/administration/reconciliation${frame.toString() ? `?${frame}` : ""}`,
        { signal },
      ).then((r) => r.administration_reconciliation);
      if (c.context.fiscal_year) filters.set("year", String(c.context.fiscal_year));
      const f = await api<Omit<FileReconciliation, "context" | "bar">>(`/administratio/reconciliation?${filters}`, { signal });
      return { ...c, ...f };
    },
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// « Chercher une autre pièce » : dépenses et recettes ouvertes, tous montants.
export function searchRecords(transactionId: number, q: string) {
  return api<{ results: ReconciliationProposal[] }>(`/administratio/reconciliation/search?${new URLSearchParams({ transaction_id: String(transactionId), q })}`).then(
    (r) => r.results,
  );
}

// One incoming transfer shared among several registrations of an activity: the
// activities with a balance to collect, and who owes what.
export type OpenRegistration = {
  participant_id: number;
  name: string;
  companions: string[];
  expected_cents: number;
  paid_cents: number;
  due_cents: number;
  // Named in the counterparty or the memo of the movement.
  named: boolean;
  url: string | null;
};
export type OpenSession = { id: number; name: string; starts_on: string | null; named_count: number; registrations: OpenRegistration[] };
export type RegistrationPart = { participant_id: number; amount_cents: number };

export function useOpenRegistrations(transactionId: number, enabled: boolean) {
  return useQuery<OpenSession[]>({
    queryKey: ["administratif", "rapprochement", "registrations", transactionId],
    queryFn: ({ signal }) =>
      api<{ sessions: OpenSession[] }>(`/administratio/reconciliation/registrations?transaction_id=${transactionId}`, { signal }).then((r) => r.sessions),
    enabled,
  });
}

export function reconcileRegistrations(transactionId: number, registrations: RegistrationPart[]) {
  return api<unknown>(`/administratio/transactions/${transactionId}/reconcile_registrations`, { method: "POST", body: { registrations } });
}

// Le geste d'une proposition (rapprocher, payer une note km, encaisser une
// inscription) : le chemin et les paramètres viennent de l'API.
export function reconcile(p: ReconciliationProposal) {
  return api<unknown>(p.action.path, { method: "POST", body: p.action.params });
}

// Rapprocher un mouvement d'une pièce qu'on vient de créer depuis lui : le même
// geste que « Rapprocher » d'une proposition (mêmes gardes : sens, exercice clôturé).
export function reconcileRecord(transaction: number, type: "Expense" | "Revenue", recordId: number) {
  return api<unknown>(`/administratio/transactions/${transaction}/reconcile`, { method: "POST", body: { document_type: type, document_id: recordId } });
}

export function undoReconciliation(id: number) {
  return api<unknown>(`/administratio/transactions/${id}/reconcile`, { method: "DELETE" });
}

export function reconciliationRefusalMessage(r: Refusal): string {
  if (r.code === "direction_mismatch") return "Cette pièce attend un mouvement dans l'autre sens : une dépense se rapproche d'une sortie, une recette d'une entrée.";
  if (r.code === "document_already_reconciled") return "Cette pièce est déjà rapprochée d'un autre mouvement.";
  if (r.code === "document_not_found") return "Cette pièce n'existe plus ou n'est pas de ce hub.";
  if (r.code === "movement_not_reconciled") return "Ce mouvement n'est plus rapproché.";
  return transactionRefusalMessage(r, "Le rapprochement n'a pas abouti. Réessaie.");
}
