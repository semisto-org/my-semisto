import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { SemosVoucher } from "./mySemosOutlet";

// GET /api/v1/my/marketplace : l'écran « Marketplace », tous mes hubs
// d'adhésion réunis (app/models/member_marketplace.rb, d'après la v1
// `MySemisto::MarketplaceController#index`). Une annonce s'ouvre, se publie et
// se corrige en v2 (`myMarketplaceListing.ts`), un débouché aussi
// (`mySemosOutlet.ts`), comme demander et modérer. Les filtres de la v1 (type, « Proposé par Semisto »,
// « Mes annonces », recherche, mode de paiement `pay`, « validées seulement » `validated`) sont tous portés.

export type AnnouncementKind = "product" | "service" | "rental";

export type Announcement = {
  id: number;
  hub_id: number;
  kind: AnnouncementKind;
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

export type Outlet = {
  id: number;
  hub_id: number;
  title: string;
  description: string | null;
  pole: string;
  price: string;
  details: string[];
};

export type AnnouncementPayment = "semos" | "donation";

// `mine` : « Mes annonces », les miennes dans tous leurs états. `pay` : le mode de
// paiement proposé, `validated` : « Validées seulement » (les filtres de la v1).
export type MarketplaceFilters = {
  kind: AnnouncementKind | null;
  semisto: boolean;
  mine?: boolean;
  q: string | null;
  pay?: AnnouncementPayment | null;
  validated?: boolean;
};

export type MyMarketplace = {
  filtres: MarketplaceFilters;
  hubs: { id: number; name: string }[];
  moderation: { to_reread: number } | null;
  debouches: Outlet[];
  // Filtré sur « Proposé par Semisto » : le solde et les bons du membre, comme la v1.
  semos?: { wallet: { status: string; balance_cents: number; spendable_cents: number } | null; vouchers: SemosVoucher[] } | null;
  announcements: Announcement[];
};

export function useMyMarketplace(filters: MarketplaceFilters) {
  const params = new URLSearchParams();
  if (filters.semisto) params.set("filter", "semisto");
  else if (filters.mine) params.set("filter", "mine");
  else if (filters.kind) params.set("kind", filters.kind);
  if (filters.q) params.set("q", filters.q);
  if (filters.pay) params.set("pay", filters.pay);
  if (filters.validated) params.set("validated", "1");
  const query = params.toString();
  return useQuery<MyMarketplace>({
    queryKey: ["my-marketplace", query],
    queryFn: ({ signal }) =>
      api<{ my_marketplace: MyMarketplace }>(`/my/marketplace${query ? `?${query}` : ""}`, { signal }).then((r) => r.my_marketplace),
    placeholderData: (previous) => previous,
  });
}
