import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import { lireMontant } from "../lib/montantSaisi";
import type { AccueilAdministratif, Colonnes, Option } from "./administratif";

// Le Comptoir d'Administratif (A15) : les produits (GET /my/administration/products)
// et les ventes (GET /my/administration/sales, /ventes/:id, /ventes/formulaire),
// réservés à la lentille `administratio`. Les types suivent les entrées OpenAPI
// des mêmes routes. Les montants sont en cents, TVA comprise.

type Coquille = Pick<AccueilAdministratif, "contexte" | "barre">;

// La structure et l'exercice de la barre passent à l'API ; le reste de
// l'adresse (tiroir, mode) reste à l'écran.
function cadre(base: string, params: URLSearchParams) {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `${base}${q ? `?${q}` : ""}`;
}

// ── Les produits ─────────────────────────────────────────────────────────────

export type ValeursProduit = {
  name: string;
  sku: string;
  price_euros: string;
  vat_rate: string;
  stock_quantity: string;
  stock_kind: string;
  active: string;
  description: string;
};

export type LigneProduit = {
  id: number;
  name: string;
  sku: string | null;
  vat_rate: string;
  price: number;
  stock: number;
  en_stock: boolean;
  value: number;
  stock_kind: string;
  active: boolean;
  description: string | null;
  valeurs: ValeursProduit;
};

export type OptionsProduit = { taux: Option[]; types_stock: Option[]; etats: Option[]; taux_defaut: string };

export type ListeProduits = Coquille & {
  colonnes: Colonnes;
  lignes: LigneProduit[];
  total: number;
  totaux: { stock: number; value: number };
  options: OptionsProduit;
};

export function useProduits(params: URLSearchParams, actif: boolean) {
  const chemin = cadre("/my/administration/products", params);
  return useQuery<ListeProduits>({
    queryKey: ["administratif", "produits", chemin],
    queryFn: ({ signal }) => api<{ administratif_produits: ListeProduits }>(chemin, { signal }).then((r) => r.administratif_produits),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function enregistrerChampProduit(id: number, champ: string, valeur: string | string[]) {
  return api<{ ligne: LigneProduit }>(`/my/administration/products/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.ligne);
}

export function enregistrerProduit(id: number | null, corps: Partial<ValeursProduit>) {
  return api<{ produit: LigneProduit }>(id ? `/my/administration/products/${id}` : "/my/administration/products", {
    method: id ? "PATCH" : "POST",
    body: corps,
  }).then((r) => r.produit);
}

export function supprimerProduit(id: number) {
  return api<void>(`/my/administration/products/${id}`, { method: "DELETE" });
}

// ── Les ventes ───────────────────────────────────────────────────────────────

export type Acheteur = { contact: boolean; nom: string; url: string | null };

export type LigneVente = {
  id: number;
  date: string | null;
  articles: string;
  buyer: Acheteur;
  payment_method: string;
  note: string | null;
  total: number;
  // Le message de l'exercice clôturé qui fige la vente, ou null.
  figee: string | null;
  note_multiligne: boolean;
  valeurs: { sold_at: string | null; payment_method: string; note: string };
};

export type ListeVentes = Coquille & {
  colonnes: Colonnes;
  lignes: LigneVente[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { total: number };
  aucune: boolean;
  options: { paiements: Option[] };
};

export type LigneSaisieVente = {
  id?: number | null;
  shop_product_id: string | null;
  product_name: string;
  unit_price_euros: string;
  quantity: string;
  vat_rate: string;
  _destroy?: boolean;
};

export type FicheVente = {
  id: number;
  date: string | null;
  articles: string;
  paiement: Option;
  acheteur: Acheteur;
  note: string | null;
  total_cents: number;
  lignes: { id: number; produit: string; prix_cents: number; quantite: number; taux: string; total_cents: number }[];
  ventilation: { taux: string; ht_cents: number; tva_cents: number; ttc_cents: number }[];
  recettes: { id: number; numero: string | null; taux: string; total_cents: number; rapprochee: boolean }[];
  exercice_cloture: string | null;
  rapprochee: boolean;
  suppression: { possible: boolean; motif_requis: boolean; refus: string | null };
  formulaire: {
    sold_at: string | null;
    payment_method: string;
    contact_id: string | null;
    contact: string | null;
    customer_label: string;
    note: string;
    lignes: LigneSaisieVente[];
  };
};

export type ProduitEnVente = { id: number; nom: string; prix_cents: number; prix: string; taux: string; taux_libelle: string; stock: number };

export type FormulaireVente = { produits: ProduitEnVente[]; taux: Option[]; taux_defaut: string; paiements: Option[]; date: string };

export function useVentes(params: URLSearchParams, actif: boolean) {
  const chemin = cadre("/my/administration/sales", params);
  return useQuery<ListeVentes>({
    queryKey: ["administratif", "ventes", chemin],
    queryFn: ({ signal }) => api<{ administratif_ventes: ListeVentes }>(chemin, { signal }).then((r) => r.administratif_ventes),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useVente(id: number | null) {
  return useQuery<FicheVente>({
    queryKey: ["administratif", "vente", id],
    queryFn: ({ signal }) => api<{ vente: FicheVente }>(`/my/administration/sales/${id}`, { signal }).then((r) => r.vente),
    enabled: id !== null,
  });
}

export function useFormulaireVente(actif: boolean) {
  return useQuery<FormulaireVente>({
    queryKey: ["administratif", "vente-formulaire"],
    queryFn: ({ signal }) => api<{ formulaire: FormulaireVente }>("/my/administration/sales/form", { signal }).then((r) => r.formulaire),
    enabled: actif,
  });
}

export function enregistrerChampVente(id: number, champ: string, valeur: string | string[]) {
  return api<{ ligne: LigneVente }>(`/my/administration/sales/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.ligne);
}

export function enregistrerVente(id: number | null, corps: Record<string, unknown>) {
  return api<{ vente: FicheVente }>(id ? `/my/administration/sales/${id}` : "/my/administration/sales", {
    method: id ? "PATCH" : "POST",
    body: corps,
  }).then((r) => r.vente);
}

export function supprimerVente(id: number) {
  return api<void>(`/my/administration/sales/${id}`, { method: "DELETE" });
}

// Un montant en cents, tel qu'on le lit à l'écran pendant la saisie (« 1 234,56 »,
// « 12.345,67 ») : `lireMontant`, la même lecture que l'API (`MontantSaisi`), pour
// le total qui suit la frappe ; vide vaut 0. Illisible : null (l'API le refusera).
export const centsSaisis = (texte: string): number | null => (texte.replace(/[\s\u00a0\u202f€]/g, "") ? lireMontant(texte) : 0);

// Une quantité tapée : un nombre entier, sinon null.
export const quantiteSaisie = (texte: string) => (/^\d+$/.test(texte.trim()) ? Number(texte.trim()) : null);
