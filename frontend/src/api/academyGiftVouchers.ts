import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";

// « Bons-cadeaux » de l'Academy (GET /my/academy/gift-vouchers), lentille
// `academio`. Les types de bon se règlent par /academio/gift_voucher_kinds
// (POST, PATCH, DELETE) ; un bon s'envoie tout de suite ou s'annule par
// POST /academio/gift_vouchers/:id/deliver et /cancel, et un bon valable
// repart par /resend. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type VoucherType = {
  id: number;
  name: string;
  description: string;
  activity_type_id: number;
  activity_type: string | null;
  price_cents: number;
  duo_price_cents: number | null;
  vat_rate: string;
  duo: boolean;
  active: boolean;
  position: number;
};

export type VoucherState = "pending" | "scheduled" | "valid" | "used" | "expired" | "cancelled";

export type Voucher = {
  id: number;
  code: string;
  type: string;
  places: number;
  used_seats: number;
  amount_cents: number;
  state: VoucherState;
  state_label: string;
  purchaser: string;
  buyer_email: string;
  beneficiary: string;
  beneficiary_email: string | null;
  sending: "now" | "scheduled" | "buyer";
  sending_on: string | null;
  delivered_on: string | null;
  expires_on: string | null;
  bought_on: string;
  order_id: number | null;
};

// 2026-12-15 : l'offre entreprises. Une commande en nombre, sa facture émise
// d'office, ses bons émis au paiement de la facture.
export type CommandState = "ordered" | "invoiced" | "paid" | "cancelled";

export type Command = {
  id: number;
  company: string;
  vat_number: string | null;
  contact: string;
  contact_email: string;
  vouchers: number;
  amount_cents: number;
  discount_percent: number;
  state: CommandState;
  state_label: string;
  invoice: { id: number; number: string | null; sent: boolean } | null;
  invoice_error: string | null;
  ordered_on: string;
  paid_on: string | null;
  tracked_link: string;
  logo: string | null;
  rows: { type: string; places: number; quantity: number; price_cents: number }[];
};

export type Discount = { threshold: number | null; percentage: number };

export type GiftVouchers = {
  tabs: Tab[];
  subtabs: Tab[];
  public_link: string | null;
  activity_types: { id: number; name: string }[];
  vat_rate: string[];
  types: VoucherType[];
  totals: { sold: number; amount_cents: number; places: number; used_seats: number };
  vouchers: Voucher[];
  companies_link: string | null;
  discount: Discount;
  orders: Command[];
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
  useWriting<{ id?: number; fields: Partial<FieldsType> }, unknown>(({ id, fields: fields }) =>
    api(id ? `/academio/gift_voucher_kinds/${id}` : "/academio/gift_voucher_kinds", { method: id ? "PATCH" : "POST", body: fields }),
  );

export const useDeleteType = () => useWriting<number, unknown>((id) => api(`/academio/gift_voucher_kinds/${id}`, { method: "DELETE" }));

export const useSendVoucher = () => useWriting<number, unknown>((id) => api(`/academio/gift_vouchers/${id}/deliver`, { method: "POST" }));

export const useResendVoucher = () => useWriting<number, unknown>((id) => api(`/academio/gift_vouchers/${id}/resend`, { method: "POST" }));

export const useCancelVoucher = () => useWriting<number, unknown>((id) => api(`/academio/gift_vouchers/${id}/cancel`, { method: "POST" }));

export const useSaveDiscount = () =>
  useWriting<{ discount_threshold: string; discount_percent: string }, unknown>((fields) =>
    api("/academio/gift_voucher_settings", { method: "PATCH", body: fields }),
  );

export const useInvoiceCommand = () => useWriting<number, unknown>((id) => api(`/academio/gift_voucher_orders/${id}/invoice`, { method: "POST" }));

export const useCancelCommand = () => useWriting<number, unknown>((id) => api(`/academio/gift_voucher_orders/${id}/cancel`, { method: "POST" }));
