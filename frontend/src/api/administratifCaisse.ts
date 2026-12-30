import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes } from "./administratif";

// La Caisse d'Administratif (GET /my/administration/cash), réservée à la
// lentille `administratio` : UNE structure à la fois, son solde sur toutes
// les dates, les mouvements de l'exercice. Les écritures passent par
// /administratio/transactions, avec les gardes du modèle (verrou d'exercice,
// mouvement figé, motif de suppression).

export type LigneMouvement = {
  id: number;
  date: string;
  amount_cents: number;
  counterpart: string | null;
  memo: string | null;
  category: string | null;
  status: string;
  source: string;
  cash_account_id: number;
  direction: "in" | "out";
  source_kind: "manual" | "bank" | "cash";
  reconciled_document: {
    type: string;
    id: number;
    name: string | null;
    url: string | null;
  } | null;
  frozen: "cash_piece" | "bank" | "reconciled" | null;
  fiscal_locked: boolean;
  edit_fields: string[];
  deletable: boolean;
};

export type Cloture = { du: string; au: string; libelle: string };

export type Caisse = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  caisse: { id: number; nom: string; structure_id: number };
  solde: { cents: number; entrees: number; sorties: number; negatif: boolean };
  periode: { du: string; au: string } | null;
  totaux: { nombre: number; entrees: number; sorties: number; net: number };
  colonnes: Colonnes;
  lignes: LigneMouvement[];
  plafond: number;
  tronque: boolean;
  clotures: Cloture[];
  categories: string[];
  grand_livre_url: string;
};

export const FILTRES_CAISSE = ["structure_id", "fiscal_year"] as const;

export function requeteCaisse(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of FILTRES_CAISSE) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/cash${q ? `?${q}` : ""}`;
}

export function useCaisse(params: URLSearchParams, actif: boolean) {
  const chemin = requeteCaisse(params);
  return useQuery<Caisse>({
    queryKey: ["administratif", "caisse", chemin],
    queryFn: ({ signal }) => api<{ administratif_caisse: Caisse }>(chemin, { signal }).then((r) => r.administratif_caisse),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export type SaisieMouvement = {
  date?: string;
  direction?: "in" | "out";
  amount_euros?: string;
  counterpart?: string;
  memo?: string;
  category?: string;
};

// Les montants partent tels qu'on les a tapés : le serveur les lit comme
// `lireMontant`, et refuse ce qui ne se lit pas.
export const creerMouvement = (caisse: number, champs: SaisieMouvement) =>
  api<unknown>("/administratio/transactions", {
    method: "POST",
    body: { cash_account_id: caisse, ...champs },
  });

export const modifierMouvement = (id: number, champs: SaisieMouvement) =>
  api<unknown>(`/administratio/transactions/${id}`, {
    method: "PATCH",
    body: champs,
  });

// UNE cellule du tableau, comme la v1 (date, tiers, libellé, catégorie, entrée, sortie).
export const champMouvement = (id: number, champ: string, valeur: string) =>
  api<{ transaction: LigneMouvement }>(`/administratio/transactions/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } });

// Un mouvement saisi à la main demande un motif, gardé au journal des pièces.
export const supprimerMouvement = (id: number, motif: string) =>
  api<void>(`/administratio/transactions/${id}`, {
    method: "DELETE",
    body: { reason: motif },
  });
