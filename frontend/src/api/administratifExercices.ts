import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, EvenementJournal, Option } from "./administratif";

// Les exercices d'une structure (GET /my/administration/fiscal-years et
// /exercices/:id), réservés à la lentille `administratio` ; les gestes aux
// admins du hub. Les types suivent les entrées OpenAPI des mêmes routes.

export type Etat = { cle: "closed" | "to_close" | "current"; libelle: string };

export type LigneExercice = {
  id: number;
  libelle: string;
  periode: string;
  annee: number;
  etat: Etat;
  recettes_cents: number;
  depenses_cents: number;
  resultat_cents: number;
};

export type ListeExercices = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  structure: { id: number; nom: string };
  sous_titre: string;
  aide: string;
  admin: boolean;
  exercices: LigneExercice[];
};

export type Controle = {
  cle: string;
  bloquant: boolean;
  niveau: string;
  libelle: string;
  aide: string;
  nombre: number;
  elements: { libelle: string; detail: string | null; url: string | null; exercice_id?: number }[];
  plus: string | null;
};

export type PiecesOuvertes = {
  titre: string;
  aide: string;
  total_cents: number;
  elements: { id: number; reference: string | null; libelle: string; tiers: string | null; total_cents: number; url: string }[];
  plus: string | null;
};

export type EtatLegal = {
  cle: string;
  libelle: string;
  lignes: { libelle: string; cents: number; precedent_cents: number | null }[];
  total: { libelle: string; cents: number; precedent_cents: number | null };
};

export type FicheExercice = LigneExercice & {
  structure: { id: number; nom: string };
  cloture: { texte: string; effet: string; sceau: string | null } | null;
  base: string;
  chiffres: { recettes_cents: number; depenses_cents: number; resultat_cents: number; tresorerie_cents: number; tresorerie_au: string };
  controles: Controle[] | null;
  cloturable: boolean;
  categories: { recettes: { categorie: string; cents: number }[]; depenses: { categorie: string; cents: number }[] };
  tresorerie: {
    ouverture_au: string;
    cloture_au: string;
    comptes: { nom: string; ouverture_cents: number; entrees_cents: number; sorties_cents: number; cloture_cents: number }[];
  };
  dettes_titre: string;
  dettes: PiecesOuvertes;
  creances: PiecesOuvertes;
  pieces: { libelle: string; texte: string }[];
  comptes_annuels: {
    aide: string;
    colonnes: { exercice: string; precedent: string | null };
    etats: EtatLegal[];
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
  journal: EvenementJournal[];
};

export function requeteExercices(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/fiscal-years${q ? `?${q}` : ""}`;
}

export function useExercices(params: URLSearchParams, actif: boolean) {
  const chemin = requeteExercices(params);
  return useQuery<ListeExercices>({
    queryKey: ["administratif", "exercices", chemin],
    queryFn: ({ signal }) => api<{ administratif_exercices: ListeExercices }>(chemin, { signal }).then((r) => r.administratif_exercices),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useFicheExercice(id: number | null) {
  return useQuery<FicheExercice>({
    queryKey: ["administratif", "exercice-fiche", id],
    queryFn: ({ signal }) => api<{ exercice: FicheExercice }>(`/my/administration/fiscal-years/${id}`, { signal }).then((r) => r.exercice),
    enabled: id !== null,
  });
}

export type ResultatGeste = { exercice: FicheExercice; message: string };

export const cloturerExercice = (id: number) => api<ResultatGeste>(`/my/administration/fiscal-years/${id}/close`, { method: "POST", body: {} });
export const rouvrirExercice = (id: number, motif: string) => api<ResultatGeste>(`/my/administration/fiscal-years/${id}/reopen`, { method: "POST", body: { motif } });
export const enregistrerAnnexe = (id: number, annexe: Record<string, unknown>) =>
  api<ResultatGeste>(`/my/administration/fiscal-years/${id}/annex`, { method: "PATCH", body: { annexe } });
export const enregistrerApprobation = (id: number, approbation: { assemblee_id: string | null; decharge_accordee: boolean; depose_le: string | null }) =>
  api<ResultatGeste>(`/my/administration/fiscal-years/${id}/approval`, { method: "PATCH", body: { approbation } });
