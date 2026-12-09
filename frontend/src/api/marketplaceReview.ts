import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { GenreAnnonce } from "./myMarketplace";

// La modération des annonces du marché (v2) : la file « À relire », valider ou
// retirer avec un motif (app/controllers/api/v1/my_marketplace_review_controller.rb,
// d'après la v1 `MySemisto::MarketplaceController#review`). Réservé aux
// modérateurs et aux admins du hub (404 sinon).

export type AnnonceARelire = {
  id: number;
  kind: GenreAnnonce;
  kind_label: string;
  title: string;
  author: { id: number; name: string; initials: string; avatar_url: string | null };
  published_on: string;
  price: string;
  excerpt: string | null;
  photo_url: string | null;
  validated: boolean;
};

export type Relecture = { title: string; hint: string; empty: string; listings: AnnonceARelire[] };

const cle = ["marketplace-review"] as const;

export function useRelecture() {
  return useQuery<Relecture>({
    queryKey: cle,
    queryFn: ({ signal }) => api<{ marketplace_review: Relecture }>("/my/marketplace/review", { signal }).then((r) => r.marketplace_review),
  });
}

export type GesteDeModeration = { geste: "approve" } | { geste: "withdraw"; motif: string };

export function useModerer(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteDeModeration) =>
      api<{ marketplace_review: Relecture; notice: string }>(`/my/marketplace/review/${id}/${g.geste}`, {
        method: "PATCH",
        body: g.geste === "withdraw" ? { withdrawal_reason: g.motif } : undefined,
      }),
    onSuccess: (r) => {
      client.setQueryData(cle, r.marketplace_review);
      void client.invalidateQueries({ queryKey: ["my-marketplace"] });
      void client.invalidateQueries({ queryKey: ["my-marketplace-listing"] });
    },
  });
}
