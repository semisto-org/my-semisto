import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Option } from "./administration";

// Les Réglages d'Administratif (A24), réservés à la lentille `administratio` :
// les structures juridiques, le référentiel des catégories, l'import CODA et
// le journal des pièces. Les écrans lisent leur vue (GET /my/administration/…)
// et écrivent par les gestes de la v1, avec les mêmes modèles.

type Frame = Pick<AdministrationHome, "contexte" | "barre">;

// Le cadre suit la personne (structure et exercice retenus) sans filtrer ces
// écrans : on passe les choix pour que la barre les garde.
function path(base: string, params: URLSearchParams, keys: readonly string[] = []) {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year", ...keys]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `${base}${q ? `?${q}` : ""}`;
}

type Message = { message: string };

// ── Structures ───────────────────────────────────────────────────────────────

export type Structure = {
  id: number;
  name: string;
  default: boolean;
  enterprise_number: string | null;
  vat_regime: Option;
  address: string | null;
  email: string | null;
  phone: string | null;
  iban: string | null;
  website: string | null;
  terms_url: string | null;
  next_invoice_number: number;
  recommand_company_id: string | null;
  depenses: number;
  recettes: number;
  manquant: string[];
  supprimable: boolean;
};

export type StructureView = Frame & { structures: Structure[]; regimes: Option[]; liens: { messages_factures: string } };

export function useStructures(params: URLSearchParams, active: boolean) {
  const url = path("/my/administration/structures", params);
  return useQuery<StructureView>({
    queryKey: ["administratif", "structures", url],
    queryFn: ({ signal }) => api<{ administratif_structures: StructureView }>(url, { signal }).then((r) => r.administratif_structures),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export type StructureInput = Partial<{
  name: string;
  enterprise_number: string;
  vat_regime: string;
  default: boolean;
  address: string;
  email: string;
  phone: string;
  iban: string;
  website: string;
  terms_url: string;
  next_invoice_number: string;
  recommand_company_id: string;
}>;

export const createStructure = (s: StructureInput) => api<Message & { structure_id: number }>("/my/administration/structures", { method: "POST", body: s });
export const editStructure = (id: number, s: StructureInput) =>
  api<Message & { structure_id: number }>(`/my/administration/structures/${id}`, { method: "PATCH", body: s });
export const deleteStructure = (id: number) => api<Message>(`/my/administration/structures/${id}`, { method: "DELETE" });

// ── Catégories ───────────────────────────────────────────────────────────────

export type Category = {
  id: number;
  label: string;
  kind: Option;
  enabled: boolean;
  system: boolean;
  depenses: number;
  recettes: number;
  premier: boolean;
  dernier: boolean;
};

export type OutsideList = { libelle: string; depenses: number; recettes: number; cote: string };

export type CategoryView = Frame & { actives: Category[]; archivees: Category[]; hors_liste: OutsideList[]; cotes: Option[] };

export function useCategories(params: URLSearchParams, active: boolean) {
  const url = path("/my/administration/categories", params);
  return useQuery<CategoryView>({
    queryKey: ["administratif", "categories", url],
    queryFn: ({ signal }) => api<{ administratif_categories: CategoryView }>(url, { signal }).then((r) => r.administratif_categories),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export const createCategory = (label: string, kind: string) =>
  api<Message & { categorie_id: number }>("/my/administration/categories", { method: "POST", body: { label, kind } });
export const editCategory = (id: number, fields: { label?: string; kind?: string; enabled?: boolean }) =>
  api<Message>(`/my/administration/categories/${id}`, { method: "PATCH", body: fields });
export const deleteCategory = (id: number, replacement: number | null) =>
  api<Message & { resultat: string }>(`/my/administration/categories/${id}${replacement ? `?replace_with=${replacement}` : ""}`, { method: "DELETE" });
export const moveCategory = (id: number, direction: "up" | "down") =>
  api<Message & { deplace: boolean }>(`/my/administration/categories/${id}/move`, { method: "PATCH", body: { direction } });
export const attachLabel = (from: string, into: number) =>
  api<Message>("/my/administration/categories/attach", { method: "POST", body: { from, into } });

// ── Import CODA ──────────────────────────────────────────────────────────────

export type Period = { du: string | null; au: string | null };
export type Check = { etat: "ok" | "ecart" | "inconnu"; ecart_cents: number | null; grand_livre_cents: number | null };

export type ImportRow = {
  id: number;
  quand: string;
  compte: string;
  fichier: string | null;
  periode: Period;
  resultat: string;
  controle: Check | null;
  par: string | null;
  defait: boolean;
};

export type ImportRecord = ImportRow & {
  soldes: { ancien_le: string | null; ancien_cents: number | null; nouveau_le: string | null; nouveau_cents: number | null };
  cree: number;
  bloquants: number;
  fichier_url: string | null;
  mouvements: {
    id: number;
    date: string;
    montant_cents: number;
    contrepartie: string | null;
    memo: string | null;
    cree: boolean;
    rapproche: boolean;
    ecarte: boolean;
    url: string;
  }[];
};

export type Preview = {
  compte: { id: number; nom: string };
  iban: string | null;
  iban_pose: boolean;
  periode: Period;
  soldes: { ancien_cents: number | null; nouveau_cents: number | null };
  comptes: { create: number; adopt: number; skip: number; ignored: number };
  mouvements: { date: string; montant_cents: number; contrepartie: string | null; memo: string | null; action: string; libelle: string }[];
};

export type CodaView = Frame & { comptes: { id: number; nom: string; iban: string | null }[]; imports: ImportRow[] };

export function useCoda(params: URLSearchParams, active: boolean) {
  const url = path("/my/administration/coda", params);
  return useQuery<CodaView>({
    queryKey: ["administratif", "coda", url],
    queryFn: ({ signal }) => api<{ administratif_coda: CodaView }>(url, { signal }).then((r) => r.administratif_coda),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useImportCoda(id: number | null) {
  return useQuery<ImportRecord>({
    queryKey: ["administratif", "coda-import", id],
    queryFn: ({ signal }) => api<{ import: ImportRecord }>(`/my/administration/coda/${id}`, { signal }).then((r) => r.import),
    enabled: id !== null,
  });
}

// L'extrait déposé : son texte, lu ici. UTF-8 quand il l'est, sinon Latin-1
// (les banques belges exportent encore les accents en ISO-8859-1), comme le
// serveur le lit. Rien ne sort ailleurs que vers l'API de My Semisto.
export const CODA_MAX = 2 * 1024 * 1024;

export async function excerptText(file: Blob): Promise<string> {
  const bytes = new Uint8Array(
    typeof file.arrayBuffer === "function"
      ? await file.arrayBuffer()
      : await new Promise<ArrayBuffer>((ok, ko) => {
          const r = new FileReader();
          r.onload = () => ok(r.result as ArrayBuffer);
          r.onerror = () => ko(r.error);
          r.readAsArrayBuffer(file);
        }),
  );
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(bytes);
  } catch {
    return new TextDecoder("iso-8859-1").decode(bytes);
  }
}

export type Excerpt = { cash_account_id: number; content: string; filename: string };

export const codaPreview = (e: Excerpt) => api<{ apercu: Preview }>("/my/administration/coda/preview", { method: "POST", body: e }).then((r) => r.apercu);
export const importCoda = (e: Excerpt) => api<Message & { import_id: number }>("/my/administration/coda", { method: "POST", body: e });
export const undoCoda = (id: number) => api<Message>(`/my/administration/coda/${id}`, { method: "DELETE" });

// ── Journal des pièces ───────────────────────────────────────────────────────

export type RecordEvent = {
  id: number;
  sequence: number;
  action: string;
  libelle: string;
  quand: string;
  qui: string;
  source: string;
  piece: { type: string; type_libelle: string; reference: string | null; id: number; url: string | null };
  structure: string | null;
  changements: { champ: string; avant: string; apres: string }[];
  motif: string | null;
  documents: { nom: string; url: string | null }[];
};

export type JournalView = Frame & {
  filtres: { type: string | null; geste: string | null; du: string | null; au: string | null };
  options: { types: Option[]; gestes: Option[] };
  chaine: { intacte: boolean; premiere_rompue: number | null };
  total: number;
  page: { offset: number; par_page: number; precedent: number | null; suivant: number | null };
  evenements: RecordEvent[];
};

export const JOURNAL_FILTERS = ["type", "intent", "since", "until", "offset"] as const;

export function useJournal(params: URLSearchParams, active: boolean) {
  const url = path("/my/administration/journal", params, JOURNAL_FILTERS);
  return useQuery<JournalView>({
    queryKey: ["administratif", "journal", url],
    queryFn: ({ signal }) => api<{ administratif_journal: JournalView }>(url, { signal }).then((r) => r.administratif_journal),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}
