import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { AnnouncementKind } from "./myMarketplace";

// La modération des annonces du marché (v2) : la file « À relire », valider ou
// retirer avec un motif (app/controllers/api/v1/my_marketplace_review_controller.rb,
// d'après la v1 `MySemisto::MarketplaceController#review`). Réservé aux
// modérateurs et aux admins du hub (404 sinon).

export type AnnouncementToReread = {
  id: number;
  kind: AnnouncementKind;
  kind_label: string;
  title: string;
  author: { id: number; name: string; initials: string; avatar_url: string | null };
  published_on: string;
  price: string;
  excerpt: string | null;
  photo_url: string | null;
  validated: boolean;
};

export type Review = { title: string; hint: string; empty: string; listings: AnnouncementToReread[] };

const key = ["marketplace-review"] as const;

export function useReview() {
  return useQuery<Review>({
    queryKey: key,
    queryFn: ({ signal }) => api<{ marketplace_review: Review }>("/my/marketplace/review", { signal }).then((r) => r.marketplace_review),
  });
}

export type ModerationAction = { gesture: "approve" } | { gesture: "withdraw"; reason: string };

export function useModerate(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: ModerationAction) =>
      api<{ marketplace_review: Review; notice: string }>(`/my/marketplace/review/${id}/${g.gesture}`, {
        method: "PATCH",
        body: g.gesture === "withdraw" ? { withdrawal_reason: g.reason } : undefined,
      }),
    onSuccess: (r) => {
      client.setQueryData(key, r.marketplace_review);
      void client.invalidateQueries({ queryKey: ["my-marketplace"] });
      void client.invalidateQueries({ queryKey: ["my-marketplace-listing"] });
    },
  });
}
