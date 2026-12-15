import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// « Bons-cadeaux » de l'Academy (GET /my/academy/gift-vouchers), lentille
// `academio`. Les types de bon se règlent par /academio/gift_voucher_kinds
// (POST, PATCH, DELETE) ; un bon s'envoie tout de suite ou s'annule par
// POST /academio/gift_vouchers/:id/deliver et /cancel. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type TypeDeBon = {
  id: number;
  nom: string;
  description: string;
  type_activite_id: number;
  type_activite: string | null;
  prix_cents: number;
  prix_duo_cents: number | null;
  taux_tva: string;
  duo: boolean;
  actif: boolean;
  position: number;
};

export type EtatBon = "pending" | "scheduled" | "valid" | "used" | "expired" | "cancelled";

export type Bon = {
  id: number;
  code: string;
  type: string;
  places: number;
  places_utilisees: number;
  montant_cents: number;
  etat: EtatBon;
  etat_libelle: string;
  acheteur: string;
  acheteur_email: string;
  beneficiaire: string;
  beneficiaire_email: string | null;
  envoi: "now" | "scheduled" | "buyer";
  envoi_le: string | null;
  livre_le: string | null;
  expire_le: string | null;
  achete_le: string;
  commande_id: number | null;
};

// 2026-12-15 : l'offre entreprises. Une commande en nombre, sa facture émise
// d'office, ses bons émis au paiement de la facture.
export type EtatCommande = "ordered" | "invoiced" | "paid" | "cancelled";

export type Commande = {
  id: number;
  entreprise: string;
  numero_tva: string | null;
  contact: string;
  contact_email: string;
  bons: number;
  montant_cents: number;
  remise_pourcentage: number;
  etat: EtatCommande;
  etat_libelle: string;
  facture: { id: number; numero: string | null; envoyee: boolean } | null;
  erreur_facture: string | null;
  commandee_le: string;
  payee_le: string | null;
  lien_suivi: string;
  logo: string | null;
  lignes: { type: string; places: number; quantite: number; prix_cents: number }[];
};

export type Remise = { seuil: number | null; pourcentage: number };

export type BonsCadeaux = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  lien_public: string | null;
  types_activite: { id: number; nom: string }[];
  taux_tva: string[];
  types: TypeDeBon[];
  totaux: { vendus: number; montant_cents: number; places: number; places_utilisees: number };
  bons: Bon[];
  lien_entreprises: string | null;
  remise: Remise;
  commandes: Commande[];
};

export type ChampsType = {
  name: string;
  description: string;
  training_type_id: string;
  price_euros: string;
  duo_price_euros: string;
  vat_rate: string;
  duo: boolean;
  active: boolean;
};

const CLE = ["academy", "gift-vouchers"] as const;

export function useBonsCadeaux(enabled = true) {
  return useQuery<BonsCadeaux>({
    queryKey: [...CLE],
    queryFn: ({ signal }) => api<{ academy_gift_vouchers: BonsCadeaux }>("/my/academy/gift-vouchers", { signal }).then((r) => r.academy_gift_vouchers),
    enabled,
  });
}

function useEcriture<V, R>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: appel, onSuccess: () => client.invalidateQueries({ queryKey: [...CLE] }) });
}

export const useEnregistrerType = () =>
  useEcriture<{ id?: number; champs: Partial<ChampsType> }, unknown>(({ id, champs }) =>
    api(id ? `/academio/gift_voucher_kinds/${id}` : "/academio/gift_voucher_kinds", { method: id ? "PATCH" : "POST", body: champs }),
  );

export const useSupprimerType = () => useEcriture<number, unknown>((id) => api(`/academio/gift_voucher_kinds/${id}`, { method: "DELETE" }));

export const useEnvoyerBon = () => useEcriture<number, unknown>((id) => api(`/academio/gift_vouchers/${id}/deliver`, { method: "POST" }));

export const useAnnulerBon = () => useEcriture<number, unknown>((id) => api(`/academio/gift_vouchers/${id}/cancel`, { method: "POST" }));

export const useEnregistrerRemise = () =>
  useEcriture<{ discount_threshold: string; discount_percent: string }, unknown>((champs) =>
    api("/academio/gift_voucher_settings", { method: "PATCH", body: champs }),
  );

export const useFacturerCommande = () => useEcriture<number, unknown>((id) => api(`/academio/gift_voucher_orders/${id}/invoice`, { method: "POST" }));

export const useAnnulerCommande = () => useEcriture<number, unknown>((id) => api(`/academio/gift_voucher_orders/${id}/cancel`, { method: "POST" }));
