import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Un débouché des pôles dans la marketplace, et l'achat
// (app/controllers/api/v1/my_semos_outlets_controller.rb), comme l'écran My
// Semisto `semos_outlets#show` et `#buy`. L'achat est immédiat et définitif
// (P33) : une clé `Idempotency-Key` par formulaire rempli, pour qu'un nouvel
// essai après une réponse perdue ne paie jamais deux fois.

export type SemosVoucher = {
  code: string;
  title: string;
  quantity: number;
  pole: string;
  outlet_id: number;
  created_on: string;
  date_text: string;
  amount_cents: number;
  status: "pending" | "honored" | "cancelled";
  status_label: string;
  promo_codes: { code: string; used: boolean; label: string }[];
};

export type PurchaseState = "no_wallet" | "other_hub" | "not_on_sale" | "sold_out" | "cap_reached" | "frozen" | "open";

export type SemosOutlet = {
  id: number;
  hub_id: number;
  title: string;
  description: string | null;
  pole: string;
  price_cents: number;
  promo_offer: string | null;
  details: { kind: "cap" | "stock" | "until"; text: string }[];
  wallet: { status: string; balance_cents: number; spendable_cents: number } | null;
  purchase: { state: PurchaseState; message: string | null; max_quantity: number | null; confirm: string | null };
  vouchers: SemosVoucher[];
};

export type SemosPurchaseDone = { my_semos_outlet: SemosOutlet; purchase: { code: string; message: string } };

export function useSemosOutlet(id: number) {
  return useQuery<SemosOutlet>({
    queryKey: ["my-semos", "outlet", id],
    queryFn: ({ signal }) => api<{ my_semos_outlet: SemosOutlet }>(`/my/semos/outlets/${id}`, { signal }).then((r) => r.my_semos_outlet),
  });
}

export function useBuyFromOutlet(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ quantity, idempotencyKey }: { quantity: number; idempotencyKey: string }) =>
      api<SemosPurchaseDone>(`/my/semos/outlets/${id}/purchases`, { method: "POST", body: { quantity, confirm: true }, idempotencyKey }),
    onSuccess: (r) => client.setQueryData(["my-semos", "outlet", id], r.my_semos_outlet),
    // Le solde, le relevé, les bons et la marketplace ont bougé, ou peut-être bougé.
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-semos"] });
      void client.invalidateQueries({ queryKey: ["my-marketplace"] });
    },
  });
}
