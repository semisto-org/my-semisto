import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { SemosVoucher } from "./mySemosOutlet";

// GET /api/v1/my/marketplace : l'écran « Marketplace », tous mes hubs
// d'adhésion réunis (app/models/marketplace_du_membre.rb, d'après la v1
// `MySemisto::MarketplaceController#index`). Une annonce s'ouvre, se publie et
// se corrige en v2 (`myMarketplaceListing.ts`), un débouché aussi
// (`mySemosOutlet.ts`) ; demander et modérer restent dans la v1, sous /my/marketplace.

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
  status: "published" | "archived" | "withdrawn";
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

// `mine` : « Mes annonces », les miennes dans tous leurs états.
export type FiltresMarketplace = { kind: GenreAnnonce | null; semisto: boolean; mine?: boolean; q: string | null };

export type MaMarketplace = {
  filtres: FiltresMarketplace;
  hubs: { id: number; name: string }[];
  moderation: { a_relire: number } | null;
  debouches: Debouche[];
  // Filtré sur « Proposé par Semisto » : le solde et les bons du membre, comme la v1.
  semos?: { wallet: { status: string; balance_cents: number; spendable_cents: number } | null; vouchers: SemosVoucher[] } | null;
  annonces: Annonce[];
};

export function useMaMarketplace(filtres: FiltresMarketplace) {
  const params = new URLSearchParams();
  if (filtres.semisto) params.set("filter", "semisto");
  else if (filtres.mine) params.set("filter", "mine");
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
  moderation: "/my/marketplace/review",
  toute: "/my/marketplace",
} as const;
