import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes } from "./administratif";

// Les factures d'achat reçues par Peppol (GET /my/administratif/peppol et
// /peppol/:id), réservées à la lentille `administratio`. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type Paiement = { payee: boolean; libelle: string };
export type Statut = { cle: string; libelle: string };
export type LienDepense = { id: number; nom: string; url: string };

export type LigneATraiter = {
  id: number;
  date: string | null;
  fournisseur: string;
  tva: string | null;
  numero: string | null;
  objet: string | null;
  ttc_cents: number;
  note_de_credit: boolean;
  paiement: Paiement;
  pdf: boolean;
};

export type LigneTraitee = {
  id: number;
  date: string | null;
  nom: string;
  fournisseur: string | null;
  numero: string | null;
  statut: Statut;
  par: string | null;
  traitee_le: string | null;
  ttc_cents: number;
  note_de_credit: boolean;
  depense: LienDepense | null;
  remettre: boolean;
};

export type VuePeppol = "a_traiter" | "traitees";

export type ListePeppol = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  vue: VuePeppol;
  compteurs: { a_traiter: number; traitees: number };
  colonnes: Colonnes;
  lignes: (LigneATraiter | LigneTraitee)[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { ttc_cents: number };
  liens: { v1: string };
};

export type DepenseCandidate = {
  id: number;
  nom: string;
  date: string | null;
  ecart: string | null;
  fournisseur: string | null;
  reference: string | null;
  statut: Statut;
  ttc_cents: number;
  ecart_cents: number;
  justifiee: boolean;
  url: string;
  // Le message de l'exercice clôturé qui la fige, ou null.
  verrou: string | null;
};

export type Proposition = DepenseCandidate & {
  niveau: { cle: "sur" | "probable" | "faible"; libelle: string };
  raisons: string[];
  alertes: string[];
  meilleure: boolean;
};

export type FichePeppol = {
  id: number;
  nom: string;
  statut: Statut;
  date: string | null;
  numero: string | null;
  objet: string | null;
  communication: string | null;
  fournisseur: { nom: string | null; tva: string | null; email: string | null; pays: string | null };
  ht_cents: number;
  tva_cents: number;
  ttc_cents: number;
  groupes_tva: { taux: string; ht_cents: number; tva_cents: number }[];
  note_de_credit: boolean;
  recue: string | null;
  paiement: Paiement;
  pdf: { nom: string; url: string } | null;
  traitement: { par: string | null; le: string | null; depense: LienDepense | null } | null;
  gestes: { creer: boolean; rattacher: boolean; ecarter: boolean; remettre: boolean };
  // Seulement tant qu'elle attend.
  verrou_creation?: string | null;
  propositions?: Proposition[];
  recherche?: { q: string | null; resultats: DepenseCandidate[] };
};

export function requetePeppol(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "exercice"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  if (params.get("vue") === "traitees") p.set("vue", "traitees");
  const q = p.toString();
  return `/my/administratif/peppol${q ? `?${q}` : ""}`;
}

export function usePeppol(params: URLSearchParams, actif: boolean) {
  const chemin = requetePeppol(params);
  return useQuery<ListePeppol>({
    queryKey: ["administratif", "peppol", chemin],
    queryFn: ({ signal }) => api<{ administratif_peppol: ListePeppol }>(chemin, { signal }).then((r) => r.administratif_peppol),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useFichePeppol(id: number | null, q: string) {
  return useQuery<FichePeppol>({
    queryKey: ["administratif", "peppol-fiche", id, q],
    queryFn: ({ signal }) =>
      api<{ facture: FichePeppol }>(`/my/administratif/peppol/${id}${q ? `?${new URLSearchParams({ q })}` : ""}`, { signal }).then((r) => r.facture),
    enabled: id !== null,
    // Une nouvelle recherche garde la fiche en place ; une autre facture, jamais.
    placeholderData: (avant, requete) => (requete?.queryKey[2] === id ? avant : undefined),
  });
}

export type ResultatGeste = { facture: FichePeppol; depense?: LienDepense; message: string };

export function gestePeppol(id: number, geste: "creer" | "rattacher" | "ecarter" | "remettre", corps: Record<string, unknown> = {}) {
  return api<ResultatGeste>(`/my/administratif/peppol/${id}/${geste}`, { method: "POST", body: corps });
}

export function releverPeppol() {
  return api<{ releve: { recuperees: number; erreurs: number; message: string; a_traiter: number } }>("/my/administratif/peppol/relever", {
    method: "POST",
    body: {},
  }).then((r) => r.releve);
}
