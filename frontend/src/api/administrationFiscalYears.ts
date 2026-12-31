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
  revenues_cents: number;
  expenses_cents: number;
  result_cents: number;
};

export type FiscalYearList = Pick<AdministrationHome, "contexte" | "barre"> & {
  structure: { id: number; nom: string };
  subtitle: string;
  help: string;
  admin: boolean;
  exercices: FiscalYearRow[];
};

export type Check = {
  cle: string;
  blocking: boolean;
  niveau: string;
  libelle: string;
  help: string;
  nombre: number;
  elements: { libelle: string; detail: string | null; url: string | null; fiscal_year_id?: number }[];
  plus: string | null;
};

export type OpenRecords = {
  titre: string;
  help: string;
  total_cents: number;
  elements: { id: number; reference: string | null; libelle: string; tiers: string | null; total_cents: number; url: string }[];
  plus: string | null;
};

export type LegalState = {
  cle: string;
  libelle: string;
  lignes: { libelle: string; cents: number; previous_cents: number | null }[];
  total: { libelle: string; cents: number; previous_cents: number | null };
};

export type FiscalYearRecord = FiscalYearRow & {
  structure: { id: number; nom: string };
  cloture: { texte: string; effect: string; seal: string | null } | null;
  base: string;
  chiffres: { revenues_cents: number; expenses_cents: number; result_cents: number; treasury_cents: number; treasury_on: string };
  controles: Check[] | null;
  cloturable: boolean;
  categories: { recettes: { categorie: string; cents: number }[]; depenses: { categorie: string; cents: number }[] };
  tresorerie: {
    opening_on: string;
    closing_on: string;
    comptes: { nom: string; opening_cents: number; entries_cents: number; outputs_cents: number; closing_cents: number }[];
  };
  debts_title: string;
  dettes: OpenRecords;
  creances: OpenRecords;
  pieces: { libelle: string; texte: string }[];
  annual_accounts: {
    help: string;
    colonnes: { exercice: string; previous: string | null };
    states: LegalState[];
    sections_help: string;
    patrimoine: { cle: string; libelle: string; total_cents: number; lignes: { libelle: string; cents: number }[] }[];
    pdf: { libelle: string; url: string };
  };
  annexe: {
    titre: string;
    frozen: boolean;
    amount_to: string;
    patrimoine: { cle: string; libelle: string; line_items: { cle: string; libelle: string; computed: boolean; cents: number }[] }[];
    texts: { cle: string; libelle: string; valeur: string | null; help: string | null }[];
  };
  approbation: {
    etape: "running" | "to_close" | "to_approve" | "to_file" | "filed";
    en_retard: boolean;
    texte: string;
    waiver: string | null;
    help: string;
    assembly_id: number | null;
    waiver_granted: boolean;
    submitted_on: string | null;
    assemblees: Option[];
    new_assembly: string;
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
    queryFn: ({ signal }) => api<{ administration_fiscal_years: FiscalYearList }>(path, { signal }).then((r) => r.administration_fiscal_years),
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
export const saveApproval = (id: number, approval: { assembly_id: string | null; waiver_granted: boolean; submitted_on: string | null }) =>
  api<ActionResult>(`/my/administration/fiscal-years/${id}/approval`, { method: "PATCH", body: { approbation: approval } });
