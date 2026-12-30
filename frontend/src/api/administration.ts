import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api, ApiError } from "./client";

// L'accueil d'Administratif (GET /my/administration/home), réservé à la
// lentille `administratio` (403 `insufficient_scope` sans elle). Les types
// suivent l'entrée OpenAPI de la même route. Les liens (`url`) mènent à
// l'écran v2 quand il existe, sinon à l'écran v1, la structure et l'exercice
// avec.

export type BarEntry = { cle: string; libelle: string; url: string; badge?: number | null };
export type BarGroup = { cle: string; libelle: string; entrees: BarEntry[] };

export type Bar = {
  accueil: BarEntry;
  groupes: BarGroup[];
  reglages: BarEntry[];
};

export type AdministrationContext = {
  structures: { id: number; nom: string }[];
  structure: { id: number; nom: string } | null;
  // null : tous les exercices.
  exercice: number | null;
  exercices: { annee: number; cloture: boolean }[];
  admin: boolean;
};

export type Indicator = { cents: number; ecart: number | null; serie: number[] };

export type PendingRecord = {
  id: number;
  libelle: string;
  detail: string | null;
  en_traitement: boolean;
  echeance: string;
  jours_de_retard: number | null;
  montant_cents: number;
  url: string;
};

export type PendingBlock = {
  titre: string;
  vide: string;
  total_cents: number;
  nombre: number;
  en_traitement: number;
  en_retard: number;
  en_retard_cents: number;
  url: string;
  autres: number;
  pieces: PendingRecord[];
};

export type ToProcessRow = {
  cle: string;
  libelle: string;
  indice: string | null;
  ton: "urgent" | "a_faire" | "association";
  nombre: number;
  montant_cents: number | null;
  url: string;
};

export type DueDate = { cle: string; date: string; titre: string; detail: string | null; jours: number; url: string };

export type RecentRecord = { id: number; libelle: string | null; date: string | null; detail: string | null; montant_cents: number; url: string };

export type AdministrationHome = {
  contexte: AdministrationContext;
  barre: Bar;
  periode: {
    libelle: string;
    annee: number;
    trimestre: { cle: string; libelle: string } | null;
    actif: "exercice" | "trimestre";
  };
  indicateurs: {
    annee_comparee: number;
    recettes: Indicator;
    depenses: Indicator;
    resultat: { cents: number; pot_commun_cents: number; serie: number[] };
    caisse: { cents: number; au: string | null; serie: number[]; url: string };
  };
  vide: boolean;
  en_suspens: { a_payer: PendingBlock; a_encaisser: PendingBlock } | null;
  a_traiter: { total: number; lignes: ToProcessRow[] } | null;
  echeances: DueDate[];
  recentes: {
    recettes: { url: string; pieces: RecentRecord[] };
    depenses: { url: string; pieces: RecentRecord[] };
  } | null;
};

// Ce que l'adresse de l'écran choisit : la structure, l'exercice (« tous » ou
// une année ; absent, celui que la session retient) et le trimestre en cours.
export type AdministrationChoice = { structure_id?: string | null; exercice?: string | null; periode?: string | null };

export function homeQuery(choice: AdministrationChoice): string {
  const params = new URLSearchParams();
  for (const [name, value] of Object.entries({ structure_id: choice.structure_id, fiscal_year: choice.exercice, period: choice.periode })) if (value) params.set(name, value);
  const q = params.toString();
  return `/my/administration/home${q ? `?${q}` : ""}`;
}

export function useAdministrationHome(choice: AdministrationChoice, active: boolean) {
  return useQuery<AdministrationHome>({
    queryKey: ["administratif", "accueil", choice.structure_id ?? null, choice.exercice ?? null, choice.periode ?? null],
    queryFn: ({ signal }) => api<{ administratif_accueil: AdministrationHome }>(homeQuery(choice), { signal }).then((r) => r.administratif_accueil),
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
  ordre: string[];
  masquees: string[];
  requises: string[];
  defaut: boolean;
  libelles: Record<string, string>;
};

// PATCH (l'ordre complet et les masquées) ou DELETE (retour au défaut).
export function saveColumns(table: string, choice: { ordre: string[]; masquees: string[] } | null) {
  return api<{ colonnes: Columns }>(`/my/administration/columns/${table}`, {
    method: choice ? "PATCH" : "DELETE",
    body: choice ? { order: choice.ordre, hidden: choice.masquees } : undefined,
  }).then((r) => r.colonnes);
}

// ── Les dépenses (GET /my/administration/expenses et /depenses/:id) ───────────

export type Option = { cle: string; libelle: string };

export type ExpenseRow = {
  id: number;
  date: string | null;
  number: string | null;
  allocation: boolean;
  supplier: { nom: string; url: string } | null;
  especes: boolean;
  name: string | null;
  category: string | null;
  poles: { id: number; nom: string; couleur: string }[];
  project: string[];
  amount_excl_vat: number;
  vat_rate: string;
  multi_taux: boolean;
  // Une pièce d'un exercice clôturé : l'exercice et les champs qui y restent libres.
  cloture: ClosedFiscalYear | null;
  status: { cle: string; libelle: string };
  payment_date: string | null;
  payment_type: string;
  piece: { etat: "present" | "manquant" | "interne" | "attendu"; nombre: number; url: string | null; titre?: string };
  rapprochements: number;
  comptes: Account[];
  total_incl_vat: number;
  // Les valeurs brutes que les cellules éditables rouvrent.
  valeurs: {
    name: string;
    category: string;
    invoice_date: string | null;
    payment_date: string | null;
    supplier_contact_id: string | null;
    pole_ids: string[];
    project_id: string | null;
    plusieurs_projets: boolean;
    amount_excl_vat: string;
    total_incl_vat: string;
    vat_rate: string;
    status: string;
    payment_type: string;
  };
};

// Un compte de trésorerie et son logo (v1 `compte_logo`) : une clé connue
// (stripe, triodos, caisse…) ou des lettres sur un fond.
export type Account = { id: number; nom: string; logo: string; fond: string | null; lettres: string | null };

export type JournalEvent = {
  id: number;
  action: string;
  libelle: string;
  quand: string;
  qui: string;
  source: string;
  changements: { champ: string; avant: string; apres: string }[];
  motif: string | null;
  documents: { nom: string; url: string | null }[];
};

// Les filtres de la v1, communs aux Dépenses et aux Recettes (mêmes paramètres).
export type RecordFilters = {
  status: string | null;
  q: string | null;
  quarter: string | null;
  pole_id: string | null;
  project_id: string | null;
  // Le projet retenu, pour le libellé du champ (la liste se cherche).
  projet: Option | null;
  montant_min: number | null;
  montant_max: number | null;
  justificatif: string | null;
  sans_justificatif: number;
  actifs: boolean;
  // projets_ventiles : le filtre « Projet ventilé » a lieu d'être.
  options: { trimestres: Option[]; poles: Option[]; projets_ventiles: boolean };
};

// Une liste de pièces (dépenses, recettes) : filtres, onglets comptés dans le
// filtre, colonnes de la personne, rangées, totaux sur tout le filtre.
export type RecordList<L> = Pick<AdministrationHome, "contexte" | "barre"> & {
  filtres: RecordFilters;
  onglets: { cle: string | null; libelle: string; nombre: number }[];
  colonnes: Columns;
  lignes: L[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { amount_excl_vat: number; total_incl_vat: number };
  aucune: boolean;
};

// Ce que la colonne Pièce d'une rangée sait : le justificatif et les mouvements rapprochés.
export type RowReceipt = {
  piece: { etat: "present" | "manquant" | "interne" | "attendu"; nombre: number; url: string | null; titre?: string };
  rapprochements: number;
  comptes: Account[];
};

export type ExpenseList = RecordList<ExpenseRow> & {
  peppol_a_traiter: number;
  liens: { nouvelle: string; peppol: string };
};

export type ExpenseRecord = {
  id: number;
  numero: string | null;
  statut: { cle: string; libelle: string };
  fournisseur: { nom: string; url: string } | null;
  especes: boolean;
  libelle: string | null;
  ttc_cents: number;
  ht_cents: number;
  tva_cents: number;
  taux: string;
  lignes: { libelle: string | null; taux: string; ht_cents: number }[];
  date_facture: string | null;
  date_paiement: string | null;
  categorie: string | null;
  poles: { id: number; nom: string; couleur: string }[];
  structure: string | null;
  ventilation: { projet: string | null; montant_cents: number }[];
  justificatifs: { id: number; nom: string; url: string; type?: string }[];
  justificatif_requis: boolean;
  mouvements: { id: number; date: string | null; compte: string | null; libelle: string | null; montant_cents: number; url: string }[];
  soldee: boolean;
  comptes: Account[];
  verrouillee: boolean;
  suppression: { possible: boolean; motif_requis: boolean; refus: string | null };
  journal: JournalEvent[];
  liens: { page: string; modifier: string; dupliquer: string };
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
    queryFn: ({ signal }) => api<{ administratif_depenses: ExpenseList }>(path, { signal }).then((r) => r.administratif_depenses),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// Le verrou d'une pièce d'un exercice clôturé (v1 : « Exercice X clôturé »).
export type ClosedFiscalYear = { exercice: string; libres: string[] };

// ── La mémoire des filtres (GET/PUT /my/administration/filters/:liste) ───────
// Même mémoire que les listes v1 (la session, par hub et par liste).

export type RememberedList = "expenses" | "revenues";

export function readRetainedFilters(list: RememberedList, signal?: AbortSignal) {
  return api<{ filtres?: Record<string, string> }>(`/my/administration/filters/${list}`, { signal }).then((r) => r.filtres ?? {});
}

export function retainFilters(list: RememberedList, filters: Record<string, string>) {
  return api<{ filtres?: Record<string, string> }>(`/my/administration/filters/${list}`, { method: "PUT", body: { filtres: filters }, keepalive: true });
}

export function useExpense(id: number | null) {
  return useQuery<ExpenseRecord>({
    queryKey: ["administratif", "depense", id],
    queryFn: ({ signal }) => api<{ depense: ExpenseRecord }>(`/my/administration/expenses/${id}`, { signal }).then((r) => r.depense),
    enabled: id !== null,
  });
}

// ── Les fournisseurs (GET /my/administration/suppliers, /:id, /by-name) ───

export type SupplierRow = {
  // La clé de la rangée : « c<id> » pour un contact, « n:<nom> » pour un nom tapé.
  cle: string;
  contact_id: number | null;
  name: string;
  role: Option;
  pieces: number;
  depenses: number;
  depenses_nb: number;
  recettes: number;
  recettes_nb: number;
  a_payer: number;
  derniere: string | null;
  membre: { etat: "en_ordre" | "echue"; jusquau: string | null } | null;
  semos: number | null;
  vat_number: string | null;
  email: string | null;
  city: string | null;
  page: string | null;
};

export type SupplierList = Pick<AdministrationHome, "contexte" | "barre"> & {
  filtres: {
    q: string | null;
    roles: string[];
    tri: string | null;
    sens: "asc" | "desc" | null;
    actifs: boolean;
    options: { roles: Option[]; tris: Option[] };
  };
  colonnes: Columns;
  lignes: SupplierRow[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { depenses: number; recettes: number; a_payer: number };
  aucun: boolean;
};

export type SupplierRecord = {
  contact_id: number | null;
  nom: string;
  role: Option;
  premiere_piece: string | null;
  derniere_piece: string | null;
  chiffres: {
    depenses_ttc: number;
    depenses_ht: number;
    depenses_nb: number;
    recettes_ttc: number;
    recettes_ht: number;
    recettes_nb: number;
    a_payer: number;
    a_payer_nb: number;
    a_encaisser: number;
    sans_justificatif: number;
  };
  facturation: { vat_number: string | null; email: string | null; phone: string | null; adresse: string | null } | null;
  // Les valeurs de la fiche de facturation (un contact du hub), pour « Modifier ».
  contact: ({ kind: string } & Record<ContactField, string | null>) | null;
  // Toutes les pièces (100 de chaque sorte au plus, comme la page v1), la plus récente d'abord.
  pieces: { type: "depense" | "recette"; id: number; date: string | null; libelle: string | null; montant_cents: number; url: string }[];
  pieces_total: { depenses: number; recettes: number };
  // Par année, ou par trimestre quand un exercice est choisi (`periode` vaut alors « T1 »…).
  par_periode: {
    mode: "annee" | "trimestre";
    annee: number | null;
    lignes: PeriodSupplier[];
    total: { depenses_ht: number; depenses_tva: number; depenses_ttc: number; recettes_ttc: number; pieces: number } | null;
  };
  // HTVA ; une dépense sur plusieurs pôles s'y partage à parts égales.
  repartition: { par_pole: PartSupplier[]; par_categorie: PartSupplier[] };
  mouvements: { a_rapprocher: TransactionSupplier; rapproches: TransactionSupplier };
  // Les années où le fournisseur a au moins une pièce, la plus récente d'abord.
  annees: number[];
  liens: { page: string | null; depenses: string; recettes: string; a_payer: string; sans_justificatif: string };
};

export type PeriodSupplier = {
  periode: string;
  annee: number | null;
  depenses_ht: number;
  depenses_tva: number;
  depenses_ttc: number;
  depenses_nb: number;
  recettes_ttc: number;
  recettes_nb: number;
};
export type PartSupplier = { pole_id?: number | null; couleur?: string; libelle: string; cents: number; nb: number };
export type TransactionSupplier = {
  total: number;
  lignes: { id: number; date: string | null; contrepartie: string | null; libelle: string | null; compte: string | null; montant_cents: number; url: string }[];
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
    queryFn: ({ signal }) => api<{ administratif_fournisseurs: SupplierList }>(path, { signal }).then((r) => r.administratif_fournisseurs),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// La fiche de facturation d'un contact, comme la v1 (`InvoiceBuyersController::FIELDS`).
export const CONTACT_FIELDS = ["organisation_name", "first_name", "last_name", "vat_number", "email", "street", "postal_code", "city", "country"] as const;
export type ContactField = (typeof CONTACT_FIELDS)[number];

export function editSupplier(id: number, fields: Partial<Record<ContactField, string>>) {
  return api<{ fournisseur: SupplierRecord }>(`/my/administration/suppliers/${id}`, { method: "PATCH", body: { contact: fields } }).then((r) => r.fournisseur);
}

// Le tiroir : un contact (`contact`) ou un nom tapé (`nom`), sur l'exercice de l'écran.
export function useSupplier(choice: { contact: number | null; nom: string | null }, params: URLSearchParams) {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  if (choice.contact === null && choice.nom) p.set("name", choice.nom);
  const q = p.toString();
  const path = `/my/administration/suppliers/${choice.contact ?? "by-name"}${q ? `?${q}` : ""}`;
  return useQuery<SupplierRecord>({
    queryKey: ["administratif", "fournisseur", path],
    queryFn: ({ signal }) => api<{ fournisseur: SupplierRecord }>(path, { signal }).then((r) => r.fournisseur),
    enabled: choice.contact !== null || !!choice.nom,
  });
}

// ── L'édition (cellule, formulaire du tiroir, suppression) ───────────────────

// Une écriture refusée : `fiscal_year_closed` (exercice clôturé) ou `invalid`,
// avec les messages, et pour une cellule le champ.
export type Refusal = { code: string; messages: string[]; field?: string | null; champs?: Record<string, string[]> };

export function refusalOf(e: unknown): Refusal {
  if (e instanceof ApiError) {
    const body = (e.details as { error?: Partial<Refusal> }).error ?? {};
    return { code: e.code, messages: body.messages ?? [], field: body.field ?? null, champs: body.champs ?? {} };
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
  return api<{ ligne: ExpenseRow }>(`/my/administration/expenses/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.ligne);
}

export type ExpenseOptions = {
  structures: Option[];
  statuts: Option[];
  taux: Option[];
  zones: Option[];
  taux_autoliquidation: Option[];
  natures: Option[];
  types: Option[];
  paiements: Option[];
  categories: string[];
  poles: (Option & { couleur: string })[];
};

export type InputRow = { id?: number | null; label: string; amount_euros: string; vat_rate: string; _destroy?: boolean };
// `projet` : le nom du projet choisi, pour le champ cherché (absent sur une ligne neuve).
export type InputAllocation = { id?: number | null; project_id: string; projet?: string | null; amount_euros: string; note: string; budget_line_id?: string | null; budget_line_settled?: boolean; _destroy?: boolean };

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
  justificatifs: { id: number; nom: string }[];
  verrouillee: boolean;
};

export type ExpenseForm = { valeurs: ExpenseValues; options: ExpenseOptions };

// `id` : Modifier ; `dupliquer` : la copie ; ni l'un ni l'autre : une pièce neuve
// (et les listes que les cellules éditables proposent).
// `depuis` : l'id d'un mouvement (Rapprochement : « Créer la dépense depuis ce
// mouvement ») ; la pièce neuve part de ses libellés, de ses dates et de son TTC.
export function useExpenseForm({
  id = null,
  dupliquer: duplicate = null,
  depuis: from = null,
  actif: active = true,
}: { id?: number | null; dupliquer?: number | null; depuis?: number | null; actif?: boolean } = {}) {
  const p = new URLSearchParams();
  if (id) p.set("id", String(id));
  if (duplicate) p.set("duplicate", String(duplicate));
  if (from && !id && !duplicate) p.set("from_transaction", String(from));
  const q = p.toString();
  return useQuery<ExpenseForm>({
    queryKey: ["administratif", "formulaire-depense", id, duplicate, from],
    queryFn: ({ signal }) => api<{ formulaire: ExpenseForm }>(`/my/administration/expenses/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.formulaire),
    enabled: active,
    staleTime: id ? 0 : 60_000,
  });
}

export function saveExpense(id: number | null, body: Record<string, unknown>) {
  return api<{ depense: ExpenseRecord }>(id ? `/my/administration/expenses/${id}` : "/my/administration/expenses", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.depense);
}

export function deleteExpense(id: number, reason: string) {
  return api<void>(`/my/administration/expenses/${id}`, { method: "DELETE", body: reason ? { reason: reason } : {} });
}

export function removeReceipt(id: number, attachmentId: number) {
  return api<{ depense: ExpenseRecord }>(`/my/administration/expenses/${id}/receipts/${attachmentId}`, { method: "DELETE" }).then((r) => r.depense);
}

// ── Les Recettes (sur le patron des Dépenses) ────────────────────────────────

export type RevenueRow = RowReceipt & {
  id: number;
  date: string | null;
  number: string | null;
  allocation: boolean;
  pole: { id: number; nom: string; couleur: string } | null;
  amount_excl_vat: number;
  category: string | null;
  name: string | null;
  // Le client, dont la fiche s'ouvre (v1 « fournisseur »).
  client: { nom: string; url: string } | null;
  especes: boolean;
  project: string[];
  vat_rate: string;
  multi_taux: boolean;
  cloture: ClosedFiscalYear | null;
  status: { cle: string; libelle: string };
  received_at: string | null;
  payment_method: string;
  total_incl_vat: number;
  // La part reversée au fonctionnement de l'ASBL, en cents.
  contribution: number | null;
  valeurs: {
    name: string;
    category: string;
    date: string | null;
    received_at: string | null;
    contact_id: string | null;
    pole_id: string | null;
    project_id: string | null;
    plusieurs_projets: boolean;
    amount_excl_vat: string;
    total_incl_vat: string;
    vat_rate: string;
    status: string;
    payment_method: string;
  };
};

export type RevenueList = RecordList<RevenueRow> & { liens: { nouvelle: string } };

export type RevenueRecord = {
  id: number;
  numero: string | null;
  statut: { cle: string; libelle: string };
  client: { nom: string; url: string } | null;
  especes: boolean;
  libelle: string | null;
  ttc_cents: number;
  ht_cents: number;
  tva_cents: number;
  taux: string;
  contribution_cents: number | null;
  // Sa facture de vente et son envoi (Peppol, email…), ou de quoi l'émettre.
  facture: { libelle: string; url: string; avoir: boolean; envoi: { canal: string | null; statut: { cle: string; libelle: string } | null } | null } | null;
  emettre_facture: string | null;
  peppol: boolean;
  lignes: { libelle: string | null; taux: string; ht_cents: number }[];
  date: string | null;
  date_encaissement: string | null;
  mode_encaissement: string;
  categorie: string | null;
  rubrique: string | null;
  pole: { id: number; nom: string; couleur: string } | null;
  structure: string | null;
  inscriptions: boolean;
  ventilation: { projet: string | null; montant_cents: number }[];
  justificatifs: { id: number; nom: string; url: string; type?: string }[];
  justificatif_requis: boolean;
  origine_interne: string | null;
  mouvements: ExpenseRecord["mouvements"];
  soldee: boolean;
  comptes: Account[];
  verrouillee: boolean;
  suppression: { possible: boolean; motif_requis: boolean; refus: string | null };
  journal: JournalEvent[];
  liens: { page: string; dupliquer_facture: string | null };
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
    queryFn: ({ signal }) => api<{ administratif_recettes: RevenueList }>(path, { signal }).then((r) => r.administratif_recettes),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useRevenue(id: number | null) {
  return useQuery<RevenueRecord>({
    queryKey: ["administratif", "recette", id],
    queryFn: ({ signal }) => api<{ recette: RevenueRecord }>(`/my/administration/revenues/${id}`, { signal }).then((r) => r.recette),
    enabled: id !== null,
  });
}

export function saveRevenueField(id: number, field: string, value: string | string[]) {
  return api<{ ligne: RevenueRow }>(`/my/administration/revenues/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.ligne);
}

export type RevenueOptions = {
  structures: Option[];
  statuts: Option[];
  taux: Option[];
  rubriques: Option[];
  encaissements: Option[];
  categories: string[];
  poles: (Option & { couleur: string })[];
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
  justificatifs: { id: number; nom: string }[];
  verrouillee: boolean;
  peppol: boolean;
};

export type RevenueForm = { valeurs: RevenueValues; options: RevenueOptions };

export function useRevenueForm({
  id = null,
  dupliquer: duplicate = null,
  depuis: from = null,
  actif: active = true,
}: { id?: number | null; dupliquer?: number | null; depuis?: number | null; actif?: boolean } = {}) {
  const p = new URLSearchParams();
  if (id) p.set("id", String(id));
  if (duplicate) p.set("duplicate", String(duplicate));
  if (from && !id && !duplicate) p.set("from_transaction", String(from));
  const q = p.toString();
  return useQuery<RevenueForm>({
    queryKey: ["administratif", "formulaire-recette", id, duplicate, from],
    queryFn: ({ signal }) => api<{ formulaire: RevenueForm }>(`/my/administration/revenues/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.formulaire),
    enabled: active,
    staleTime: id ? 0 : 60_000,
  });
}

export function saveRevenue(id: number | null, body: Record<string, unknown>) {
  return api<{ recette: RevenueRecord }>(id ? `/my/administration/revenues/${id}` : "/my/administration/revenues", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.recette);
}

export function deleteRevenue(id: number, reason: string) {
  return api<void>(`/my/administration/revenues/${id}`, { method: "DELETE", body: reason ? { reason: reason } : {} });
}

export function removeRevenueReceipt(id: number, attachmentId: number) {
  return api<{ recette: RevenueRecord }>(`/my/administration/revenues/${id}/receipts/${attachmentId}`, { method: "DELETE" }).then((r) => r.recette);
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

export type TransactionList = Pick<AdministrationHome, "contexte" | "barre"> & {
  colonnes: Columns;
  lignes: TransactionRow[];
  comptes: AccountTransaction[];
  onglets: { cle: string | null; libelle: string; nombre: number }[];
  filtres: { status: string | null; q: string | null; cash_account_id: string | null; actifs: boolean };
  totaux: Ledger["totals"];
  categories: string[];
  aucun: boolean;
  plafond: number | null;
  tronque: boolean;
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
      const c = await api<{ administratif_mouvements: Pick<TransactionList, "contexte" | "barre" | "colonnes"> }>(
        `/my/administration/transactions${frame.toString() ? `?${frame}` : ""}`,
        { signal },
      ).then((r) => r.administratif_mouvements);
      const p = new URLSearchParams({ all: "true" });
      if (c.contexte.exercice) p.set("year", String(c.contexte.exercice));
      if (status) p.set("tab", status);
      if (q) p.set("q", q);
      if (account) p.set("cash_account_id", account);
      const g = await api<Ledger>(`/administratio/transactions?${p}`, { signal });
      return {
        ...c,
        lignes: g.transactions,
        comptes: g.accounts,
        onglets: [{ cle: null, libelle: "Tous", nombre: g.count_all }, ...TRANSACTION_TABS.map(([key, label]) => ({ cle: key, libelle: label, nombre: g.counts_by_tab[key] ?? 0 }))],
        filtres: { status, q, cash_account_id: account, actifs: Boolean(q || account) },
        totaux: g.totals,
        categories: g.category_labels,
        aucun: g.count_all === 0 && !q && !account,
        plafond: g.cap ?? null,
        tronque: Boolean(g.capped),
      };
    },
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export type TransactionRecord = TransactionRow & {
  exercice_cloture: string | null;
  journal: JournalEvent[];
  suppression: { possible: boolean; motif_requis: boolean; refus: string | null };
};

export function useTransaction(id: number | null) {
  return useQuery<TransactionRecord>({
    queryKey: ["administratif", "mouvement", id],
    queryFn: ({ signal }) =>
      Promise.all([
        api<{ transaction: TransactionRow }>(`/administratio/transactions/${id}`, { signal }),
        api<{ mouvement: Omit<TransactionRecord, keyof TransactionRow> & { id: number } }>(`/my/administration/transactions/${id}`, { signal }),
      ]).then(([l, m]) => ({ ...l.transaction, ...m.mouvement })),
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
export type OptionGroup = { libelle: string | null; options: Option[] };

export function searchContacts(q: string, signal?: AbortSignal): Promise<OptionGroup[]> {
  return api<{ contacts: Option[] }>(`/my/administration/contacts?${new URLSearchParams({ q })}`, { signal }).then((r) => [{ libelle: null, options: r.contacts }]);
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
  return api<{ groupes: OptionGroup[] }>(`/my/administration/projects?${params}`, { signal }).then((r) => r.groupes);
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
  propositions?: ReconciliationProposal[];
  reconciled_document?: { type: string; id: number; name: string | null; url: string | null } | null;
};

export type FileReconciliation = Pick<AdministrationHome, "contexte" | "barre"> & {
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

export const RECONCILIATION_VIEWS: Record<string, ReconciliationView> = { a_traiter: "to_process", ecartes: "ignored", rapproches: "reconciled" };

// `status` dans l'adresse (rien : à traiter ; ecartes, rapproches), comme les
// onglets des autres écrans ; les filtres q, compte, sens, mois ; la page.
export function useReconciliation(params: URLSearchParams, active: boolean) {
  const frame = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) if (params.get(key)) frame.set(key, params.get(key)!);
  const view = RECONCILIATION_VIEWS[params.get("status") ?? ""] ?? "to_process";
  const filters = new URLSearchParams({ view: view });
  for (const [address, api] of [["q", "q"], ["account", "account_id"], ["direction", "direction"], ["month", "month"], ["page", "page"]] as const) {
    const v = params.get(address)?.trim();
    if (v) filters.set(api, v);
  }
  return useQuery<FileReconciliation>({
    queryKey: ["administratif", "rapprochement", frame.toString(), filters.toString()],
    queryFn: async ({ signal }) => {
      const c = await api<{ administratif_rapprochement: Pick<FileReconciliation, "contexte" | "barre"> }>(
        `/my/administration/reconciliation${frame.toString() ? `?${frame}` : ""}`,
        { signal },
      ).then((r) => r.administratif_rapprochement);
      if (c.contexte.exercice) filters.set("year", String(c.contexte.exercice));
      const f = await api<Omit<FileReconciliation, "contexte" | "barre">>(`/administratio/reconciliation?${filters}`, { signal });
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
