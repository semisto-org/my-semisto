import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/marketplace : l'écran « Marketplace », tous mes hubs
// d'adhésion réunis (app/models/marketplace_du_membre.rb, d'après la v1
// `MySemisto::MarketplaceController#index`). Lecture seule : publier,
// demander, modérer restent dans la v1, sous /my/marketplace.

export type GenreAnnonce = "product" | "service" | "rental";

export type Annonce = {
  id: number;
  hub_id: number;
  kind: GenreAnnonce;
  kind_label: string;
  title: string;
  author: { id: number; name: string };
  mine: boolean;
  validated: boolean;
  price: string;
  location: string;
  online: boolean;
  stock: string;
  photo_url: string | null;
};

export type Debouche = {
  id: number;
  hub_id: number;
  title: string;
  description: string | null;
  pole: string;
  price: string;
  details: string[];
};

export type FiltresMarketplace = { kind: GenreAnnonce | null; semisto: boolean; q: string | null };

export type MaMarketplace = {
  filtres: FiltresMarketplace;
  hubs: { id: number; name: string }[];
  moderation: { a_relire: number } | null;
  debouches: Debouche[];
  annonces: Annonce[];
};

export function useMaMarketplace(filtres: FiltresMarketplace) {
  const params = new URLSearchParams();
  if (filtres.semisto) params.set("filter", "semisto");
  else if (filtres.kind) params.set("kind", filtres.kind);
  if (filtres.q) params.set("q", filtres.q);
  const query = params.toString();
  return useQuery<MaMarketplace>({
    queryKey: ["my-marketplace", query],
    queryFn: ({ signal }) =>
      api<{ my_marketplace: MaMarketplace }>(`/my/marketplace${query ? `?${query}` : ""}`, { signal }).then((r) => r.my_marketplace),
    placeholderData: (precedent) => precedent,
  });
}

// Les pages de la v1 (espace membre, sous /my) : une annonce s'y ouvre sans
// choisir de hub, la v1 lit tous les hubs d'adhésion.
export const V1Marketplace = {
  annonce: (id: number) => `/my/marketplace/${id}`,
  debouche: (id: number) => `/my/marketplace/semisto/${id}`,
  proposer: "/my/marketplace/new",
  echanges: "/my/marketplace/orders",
  moderation: "/my/marketplace/review",
  toute: "/my/marketplace",
} as const;
