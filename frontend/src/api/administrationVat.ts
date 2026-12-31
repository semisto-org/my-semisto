import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns } from "./administration";

// La TVA du trimestre d'Administratif (GET /my/administration/vat), réservée à
// la lentille `administratio`. Les montants sont en cents, au cent près de la
// v1 (`VatReturn`). Les types suivent l'entrée OpenAPI de la même route.

export type Choice = { valeur: string; libelle: string };

export type Missing = { cle: string; niveau: "bloque" | "a_verifier"; libelle: string; help: string; fields: string[] };

export type Document = { id: number; nom: string; url: string };

type SharedRecord = {
  id: number;
  date: string | null;
  libelle: string;
  contrepartie: string | null;
  vat_number: string | null;
  rate: { valeur: string; libelle: string; multi: boolean };
  categorie: string | null;
  statut: string;
  status_label: string;
  documents: Document[];
  receipt_required: boolean;
  origine_interne: string | null;
  internal_origin_label: string | null;
  ht: number;
  tva: number;
  ttc: number;
  numero: string | null;
  manques: Missing[];
  locked: boolean;
  // Les champs que la cellule laisse corriger (liste blanche, verrou d'exercice).
  fields: string[];
  url: string;
};

export type ExpenseRecord = SharedRecord & {
  sorte: "depense";
  zone: string;
  zone_label: string;
  nature: string | null;
  kind_label: string | null;
  autoliquidation: string | null;
  type: string;
  type_label: string;
  poles: { id: number; libelle: string }[];
  vat_reverse_charged: number;
};

export type RevenueRecord = SharedRecord & {
  sorte: "recette" | "shop";
  section: string | null;
  section_label: string | null;
  pole: { id: number; libelle: string } | null;
};

export type RecordItem = ExpenseRecord | RevenueRecord;

export type Grid = { code: string; libelle: string; montant: number; total: boolean };

export type CheckItem = {
  sorte: "depense" | "recette" | "mouvement";
  id: number;
  libelle: string;
  montant: number;
  url: string;
  date?: string | null;
  compte?: string | null;
  memo?: string | null;
};

export type Vat = Pick<AdministrationHome, "contexte" | "barre"> & {
  subtitle: string;
  filtres: {
    structures: { id: number; nom: string }[];
    structure_id: number | null;
    exercice: number | null;
    exercices: { annee: number; cloture: boolean }[];
    quarters: { cle: string; libelle: string }[];
    trimestre: { cle: string; libelle: string; debut: string; fin: string; echeance: string };
  };
  franchise: { titre: string; help: string } | null;
  verrou: { exercice: string; message: string } | null;
  synthese: {
    recettes_ht: number;
    revenues_incl_vat: number;
    depenses_ht: number;
    expenses_incl_vat: number;
    result_excl_vat: number;
    solde: number;
    direction: "a_payer" | "a_recuperer";
    balance_label: string;
    verdict: { texte: string; compte: string | null } | null;
  };
  completeness: {
    prete: boolean;
    message: string | null;
    controles: { cle: string; libelle: string; nombre: number; elements: CheckItem[]; autres: number }[];
  };
  grids: {
    sorties: Grid[];
    entrees: Grid[];
    out_of_scope: { libelle: string; montant: number };
    balances: Grid[];
    note: string;
  } | null;
  ventilation: {
    lignes: { rate: string; libelle: string; depenses_ht: number; depenses_tva: number; recettes_ht: number; revenues_vat: number }[];
    total: { depenses_ht: number; depenses_tva: number; recettes_ht: number; revenues_vat: number };
    vide: string | null;
  };
  depot: {
    echeance: string;
    past_due_date: boolean;
    regularisations: {
      lignes: { id: number; grille: string; libelle: string; montant: number; motif: string }[];
      grids: { code: string; libelle: string }[];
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
      en_retard: boolean;
      a_payer: boolean;
      paid: boolean;
      ecarts: { code: string; libelle: string; depose: number; computed: number }[];
    } | null;
    intervat: { pret: boolean; manques: string[]; url: string };
  } | null;
  pieces: {
    tab: "expenses" | "revenues" | "shop";
    to_fix: boolean;
    colonnes: Columns;
    onglets: { cle: "expenses" | "revenues" | "shop"; libelle: string; nombre: number; to_fix: number }[];
    lignes: RecordItem[];
    vide: string | null;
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
    poles: { id: number; libelle: string }[];
    expense_categories: string[];
    revenue_categories: string[];
    contacts: string[];
  };
  gestes: { correct_records: boolean; submit: boolean };
  // intervat : avec restitution=1 quand le dépôt inscrit l'a demandée ; intervat_restitution :
  // avant le dépôt, le même fichier qui demande la restitution d'un crédit (null sans crédit).
  liens: { depenses: string; recettes: string; listing: string; intervat: string; intervat_refund: string | null; structures: string };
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
    queryFn: ({ signal }) => api<{ tva: Vat }>(path, { signal }).then((r) => r.tva),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// Un champ d'une pièce (PATCH) : la réponse rend la page recalculée.
export function correctRecord(path: string, record: RecordItem, field: string, value: string | string[]) {
  const kind = record.sorte === "depense" ? "expense" : "revenue";
  const filters = Object.fromEntries(new URLSearchParams(path.split("?")[1] ?? ""));
  return api<{ piece: RecordItem; tva: Omit<Vat, "contexte" | "barre">; message: string }>(`/my/administration/vat/records/${kind}/${record.id}`, {
    method: "PATCH",
    body: { ...filters, champ: field, valeur: value },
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

export type ListingClients = Pick<AdministrationHome, "contexte" | "barre"> & {
  year: number;
  years: number[];
  structure: { id: number; nom: string } | null;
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
  fichier?: string;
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
    queryFn: ({ signal }) => api<{ tva_listing: ListingClients }>(`/my/administration/vat/listing${q ? `?${q}` : ""}`, { signal }).then((r) => r.tva_listing),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}
