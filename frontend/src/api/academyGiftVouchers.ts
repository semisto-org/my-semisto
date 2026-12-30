import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";

// « Bons-cadeaux » de l'Academy (GET /my/academy/gift-vouchers), lentille
// `academio`. Les types de bon se règlent par /academio/gift_voucher_kinds
// (POST, PATCH, DELETE) ; un bon s'envoie tout de suite ou s'annule par
// POST /academio/gift_vouchers/:id/deliver et /cancel. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type VoucherType = {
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

export type VoucherState = "pending" | "scheduled" | "valid" | "used" | "expired" | "cancelled";

export type Voucher = {
  id: number;
  code: string;
  type: string;
  places: number;
  places_utilisees: number;
  montant_cents: number;
  etat: VoucherState;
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
export type CommandState = "ordered" | "invoiced" | "paid" | "cancelled";

export type Command = {
  id: number;
  entreprise: string;
  numero_tva: string | null;
  contact: string;
  contact_email: string;
  bons: number;
  montant_cents: number;
  remise_pourcentage: number;
  etat: CommandState;
  etat_libelle: string;
  facture: { id: number; numero: string | null; envoyee: boolean } | null;
  erreur_facture: string | null;
  commandee_le: string;
  payee_le: string | null;
  lien_suivi: string;
  logo: string | null;
  lignes: { type: string; places: number; quantite: number; prix_cents: number }[];
};

export type Discount = { seuil: number | null; pourcentage: number };

export type GiftVouchers = {
  onglets: Tab[];
  sous_onglets: Tab[];
  lien_public: string | null;
  types_activite: { id: number; nom: string }[];
  taux_tva: string[];
  types: VoucherType[];
  totaux: { vendus: number; montant_cents: number; places: number; places_utilisees: number };
  bons: Voucher[];
  lien_entreprises: string | null;
  remise: Discount;
  commandes: Command[];
};

export type FieldsType = {
  name: string;
  description: string;
  training_type_id: string;
  price_euros: string;
  duo_price_euros: string;
  vat_rate: string;
  duo: boolean;
  active: boolean;
};

const KEY = ["academy", "gift-vouchers"] as const;

export function useGiftVouchers(enabled = true) {
  return useQuery<GiftVouchers>({
    queryKey: [...KEY],
    queryFn: ({ signal }) => api<{ academy_gift_vouchers: GiftVouchers }>("/my/academy/gift-vouchers", { signal }).then((r) => r.academy_gift_vouchers),
    enabled,
  });
}

function useWriting<V, R>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: call, onSuccess: () => client.invalidateQueries({ queryKey: [...KEY] }) });
}

export const useSaveType = () =>
  useWriting<{ id?: number; champs: Partial<FieldsType> }, unknown>(({ id, champs: fields }) =>
    api(id ? `/academio/gift_voucher_kinds/${id}` : "/academio/gift_voucher_kinds", { method: id ? "PATCH" : "POST", body: fields }),
  );

export const useDeleteType = () => useWriting<number, unknown>((id) => api(`/academio/gift_voucher_kinds/${id}`, { method: "DELETE" }));

export const useSendVoucher = () => useWriting<number, unknown>((id) => api(`/academio/gift_vouchers/${id}/deliver`, { method: "POST" }));

export const useCancelVoucher = () => useWriting<number, unknown>((id) => api(`/academio/gift_vouchers/${id}/cancel`, { method: "POST" }));

export const useSaveDiscount = () =>
  useWriting<{ discount_threshold: string; discount_percent: string }, unknown>((fields) =>
    api("/academio/gift_voucher_settings", { method: "PATCH", body: fields }),
  );

export const useInvoiceCommand = () => useWriting<number, unknown>((id) => api(`/academio/gift_voucher_orders/${id}/invoice`, { method: "POST" }));

export const useCancelCommand = () => useWriting<number, unknown>((id) => api(`/academio/gift_voucher_orders/${id}/cancel`, { method: "POST" }));
