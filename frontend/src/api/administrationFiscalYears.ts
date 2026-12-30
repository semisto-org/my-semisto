import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, JournalEvent, Option } from "./administration";

// Les exercices d'une structure (GET /my/administration/fiscal-years et
// /exercices/:id), réservés à la lentille `administratio` ; les gestes aux
// admins du hub. Les types suivent les entrées OpenAPI des mêmes routes.

export type State = { cle: "closed" | "to_close" | "current"; libelle: string };

export type FiscalYearRow = {
  id: number;
  libelle: string;
  periode: string;
  annee: number;
  etat: State;
  recettes_cents: number;
  depenses_cents: number;
  resultat_cents: number;
};

export type FiscalYearList = Pick<AdministrationHome, "contexte" | "barre"> & {
  structure: { id: number; nom: string };
  sous_titre: string;
  aide: string;
  admin: boolean;
  exercices: FiscalYearRow[];
};

export type Check = {
  cle: string;
  bloquant: boolean;
  niveau: string;
  libelle: string;
  aide: string;
  nombre: number;
  elements: { libelle: string; detail: string | null; url: string | null; exercice_id?: number }[];
  plus: string | null;
};

export type OpenRecords = {
  titre: string;
  aide: string;
  total_cents: number;
  elements: { id: number; reference: string | null; libelle: string; tiers: string | null; total_cents: number; url: string }[];
  plus: string | null;
};

export type LegalState = {
  cle: string;
  libelle: string;
  lignes: { libelle: string; cents: number; precedent_cents: number | null }[];
  total: { libelle: string; cents: number; precedent_cents: number | null };
};

export type FiscalYearRecord = FiscalYearRow & {
  structure: { id: number; nom: string };
  cloture: { texte: string; effet: string; sceau: string | null } | null;
  base: string;
  chiffres: { recettes_cents: number; depenses_cents: number; resultat_cents: number; tresorerie_cents: number; tresorerie_au: string };
  controles: Check[] | null;
  cloturable: boolean;
  categories: { recettes: { categorie: string; cents: number }[]; depenses: { categorie: string; cents: number }[] };
  tresorerie: {
    ouverture_au: string;
    cloture_au: string;
    comptes: { nom: string; ouverture_cents: number; entrees_cents: number; sorties_cents: number; cloture_cents: number }[];
  };
  dettes_titre: string;
  dettes: OpenRecords;
  creances: OpenRecords;
  pieces: { libelle: string; texte: string }[];
  comptes_annuels: {
    aide: string;
    colonnes: { exercice: string; precedent: string | null };
    etats: LegalState[];
    rubriques_aide: string;
    patrimoine: { cle: string; libelle: string; total_cents: number; lignes: { libelle: string; cents: number }[] }[];
    pdf: { libelle: string; url: string };
  };
  annexe: {
    titre: string;
    figee: boolean;
    montant_au: string;
    patrimoine: { cle: string; libelle: string; postes: { cle: string; libelle: string; calcule: boolean; cents: number }[] }[];
    textes: { cle: string; libelle: string; valeur: string | null; aide: string | null }[];
  };
  approbation: {
    etape: "running" | "to_close" | "to_approve" | "to_file" | "filed";
    en_retard: boolean;
    texte: string;
    decharge: string | null;
    aide: string;
    assemblee_id: number | null;
    decharge_accordee: boolean;
    depose_le: string | null;
    assemblees: Option[];
    nouvelle_assemblee: string;
  };
  gestes: { cloturer: boolean; rouvrir: boolean; annexe: boolean; approbation: boolean };
  confirmations: { cloturer: string; rouvrir: string };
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
    queryFn: ({ signal }) => api<{ administratif_exercices: FiscalYearList }>(path, { signal }).then((r) => r.administratif_exercices),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useFiscalYearRecord(id: number | null) {
  return useQuery<FiscalYearRecord>({
    queryKey: ["administratif", "exercice-fiche", id],
    queryFn: ({ signal }) => api<{ exercice: FiscalYearRecord }>(`/my/administration/fiscal-years/${id}`, { signal }).then((r) => r.exercice),
    enabled: id !== null,
  });
}

export type ActionResult = { exercice: FiscalYearRecord; message: string };

export const closeFiscalYear = (id: number) => api<ActionResult>(`/my/administration/fiscal-years/${id}/close`, { method: "POST", body: {} });
export const reopenFiscalYear = (id: number, reason: string) => api<ActionResult>(`/my/administration/fiscal-years/${id}/reopen`, { method: "POST", body: { motif: reason } });
export const saveAnnex = (id: number, annex: Record<string, unknown>) =>
  api<ActionResult>(`/my/administration/fiscal-years/${id}/annex`, { method: "PATCH", body: { annexe: annex } });
export const saveApproval = (id: number, approval: { assemblee_id: string | null; decharge_accordee: boolean; depose_le: string | null }) =>
  api<ActionResult>(`/my/administration/fiscal-years/${id}/approval`, { method: "PATCH", body: { approbation: approval } });
