import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// The marketplace exchanges (app/controllers/api/v1/my_marketplace_orders_controller.rb,
// after the v1 `MySemisto::MarketplaceOrdersController`): « Mes échanges », one
// exchange with the gestures open to the one looking, « Je prends » from a
// listing. Texts come from the server, in the v1 words.

export type OrderStatus = "requested" | "accepted" | "refused" | "received" | "cancelled";

export type OrderRow = {
  id: number;
  role: "seller" | "buyer";
  listing: { id: number; title: string };
  quantity: number | null;
  period: string | null;
  other: { id: number; name: string };
  price: string;
  status: OrderStatus;
  status_label: string;
  created_on: string;
};

export type OrderPage = OrderRow & {
  heading: string;
  next_step: string;
  payment_pending: string | null;
  payment_kind: "semos" | "donation";
  message: { label: string; text: string } | null;
  seller_note: { label: string; text: string } | null;
  gestures: {
    answer: { note_label: string } | null;
    receive: { label: string; confirm: string } | null;
    pay: { hint: string } | null;
    cancel: boolean;
  };
};

export type OrderRequestInput = {
  quantity?: number;
  starts_on?: string;
  ends_on?: string;
  payment_kind: "semos" | "donation";
  message: string;
};

const pageKey = (id: number) => ["my-marketplace-order", id] as const;

export function useMarketplaceOrders() {
  return useQuery<{ incoming: OrderRow[]; outgoing: OrderRow[] }>({
    queryKey: ["my-marketplace-orders"],
    queryFn: ({ signal }) =>
      api<{ marketplace_orders: { incoming: OrderRow[]; outgoing: OrderRow[] } }>("/my/marketplace/exchanges", { signal }).then((r) => r.marketplace_orders),
  });
}

export function useMarketplaceOrder(id: number, paid: boolean) {
  return useQuery<OrderPage>({
    queryKey: [...pageKey(id), paid],
    queryFn: ({ signal }) =>
      api<{ marketplace_order: OrderPage }>(`/my/marketplace/exchanges/${id}${paid ? "?paid=1" : ""}`, { signal }).then((r) => r.marketplace_order),
    enabled: Number.isInteger(id) && id > 0,
    // Back from Stripe, the donation waits for its webhook: look again until
    // it is confirmed, as the v1 page updates itself.
    refetchInterval: (q) => (q.state.data?.payment_pending ? 5000 : false),
  });
}

export function useRequestOrder(listingId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (input: OrderRequestInput) =>
      api<{ marketplace_order: { id: number; message: string } }>(`/my/marketplace/listings/${listingId}/exchanges`, { method: "POST", body: input }).then(
        (r) => r.marketplace_order,
      ),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: ["my-marketplace-orders"] });
      void client.invalidateQueries({ queryKey: ["my-marketplace-listing", listingId] });
    },
  });
}

// What a gesture answers: the exchange as it now stands, and the v1 sentence.
export type OrderAfterGesture = OrderPage & { flash: string };

type Gesture =
  | { kind: "accept" | "refuse"; note: string }
  | { kind: "cancel" }
  // One key for this screen: a « Reçu » sent again (a double tap, a retry
  // after a lost answer) gets the first result, and the Semos leave once.
  | { kind: "receive"; idempotencyKey: string };

export function useOrderGesture(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: Gesture) =>
      api<{ marketplace_order: OrderAfterGesture }>(`/my/marketplace/exchanges/${id}/${g.kind}`, {
        method: "PATCH",
        body: g.kind === "accept" || g.kind === "refuse" ? { seller_note: g.note } : {},
        idempotencyKey: g.kind === "receive" ? g.idempotencyKey : undefined,
      }).then((r) => r.marketplace_order),
    onSuccess: ({ flash: _flash, ...order }) => {
      client.setQueriesData<OrderPage>({ queryKey: pageKey(id) }, order);
      void client.invalidateQueries({ queryKey: ["my-marketplace-orders"] });
      void client.invalidateQueries({ queryKey: ["my-semos"] });
    },
  });
}

export function usePayOrder(id: number) {
  return useMutation({
    mutationFn: (method: "bancontact" | "card") =>
      api<{ marketplace_order: { id: number; checkout_url: string } }>(`/my/marketplace/exchanges/${id}/pay`, { method: "POST", body: { method } }).then(
        (r) => r.marketplace_order.checkout_url,
      ),
  });
}
