import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Option } from "./administratif";

// Le budget annuel d'une structure (GET /my/administration/budget), réservé à
// la lentille `administratio` ; l'approbation aux admins du hub. Les types
// suivent les entrées OpenAPI des mêmes routes.

export type Sens = "revenue" | "expense";

export type RangeeBudget = {
  cle: string;
  ligne_id: number | null;
  sens: Sens;
  pole: Option | null;
  pole_libelle: string;
  categorie: string | null;
  categorie_libelle: string;
  hors_budget: boolean;
  budget_cents: number;
  realise_cents: number;
  ecart_cents: number;
  defavorable: boolean;
  pourcent: number | null;
  budgeter_cents: number | null;
  confirmation_retrait: string | null;
};

export type SectionBudget = {
  cle: Sens;
  libelle: string;
  lignes: RangeeBudget[];
  total: { budget_cents: number; realise_cents: number; ecart_cents: number };
};

export type Budget = {
  id: number;
  statut: { cle: "draft" | "approved"; libelle: string };
  bandeau: { titre: string; effet: string | null };
  ecoule_pourcent: number;
  ecoule: string;
  indicateurs: { cle: string; libelle: string; realise_cents: number; budget_cents: number }[];
  sections: SectionBudget[];
  notes: string;
  aide_rapprochement: string;
  gestes: { lignes: boolean; notes: boolean; preremplir: boolean; approuver: boolean; retirer: boolean };
  confirmations: { preremplir: string; retirer: string };
  preremplir: string;
  approbation: {
    aide: string;
    assemblee: Option | null;
    assemblees: Option[];
    nouvelle_assemblee: string;
    admins_seulement: string | null;
  };
  poles: Option[];
  categories: Record<Sens, string[]>;
};

export type VueBudget = {
  structure: { id: number; nom: string };
  annee: number;
  annees: number[];
  admin: boolean;
  budget: Budget | null;
  vide: { titre: string; aide: string; preremplir: string; page_blanche: string } | null;
};

export type EcranBudget = Pick<AccueilAdministratif, "contexte" | "barre"> & VueBudget;

export type ResultatBudget = { budget: VueBudget; message: string; ligne_id: number | null };

export function requeteBudget(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year", "year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  // `year` : le nom v1 que portent les liens de l'échéancier.
  const year = params.get("year");
  if (year && !p.has("year")) p.set("year", year);
  const q = p.toString();
  return `/my/administration/budget${q ? `?${q}` : ""}`;
}

export const cleBudget = (chemin: string) => ["administratif", "budget", chemin] as const;

export function useBudget(params: URLSearchParams, actif: boolean) {
  const chemin = requeteBudget(params);
  return useQuery<EcranBudget>({
    queryKey: cleBudget(chemin),
    queryFn: ({ signal }) => api<{ administratif_budget: EcranBudget }>(chemin, { signal }).then((r) => r.administratif_budget),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export const creerBudget = (structureId: number, annee: number, preremplir: boolean) =>
  api<ResultatBudget>("/my/administration/budget", { method: "POST", body: { structure_id: structureId, year: annee, preremplir } });
export const enregistrerNotes = (id: number, notes: string) => api<ResultatBudget>(`/my/administration/budget/${id}`, { method: "PATCH", body: { notes } });
export const approuverBudget = (id: number, assembleeId: string) =>
  api<ResultatBudget>(`/my/administration/budget/${id}/approval`, { method: "PATCH", body: { assemblee_id: assembleeId } });
export const retirerApprobation = (id: number) => api<ResultatBudget>(`/my/administration/budget/${id}/approval`, { method: "DELETE" });
export const ajouterLigne = (id: number, ligne: { sens: Sens; pole_id: string | null; categorie: string | null; montant: string }) =>
  api<ResultatBudget>(`/my/administration/budget/${id}/lines`, { method: "POST", body: ligne });
export const modifierLigne = (id: number, changements: { montant?: string }) =>
  api<ResultatBudget>(`/my/administration/budget/lines/${id}`, { method: "PATCH", body: changements });
export const retirerLigne = (id: number) => api<ResultatBudget>(`/my/administration/budget/lines/${id}`, { method: "DELETE" });
