import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { AnnouncementKind } from "./myMarketplace";

// The page of a marketplace listing, and the form to publish or correct one's
// own (app/controllers/api/v1/my_marketplace_listings_controller.rb, after the
// v1 `MySemisto::MarketplaceController`). Every hub the member belongs to is
// read together: no X-Hub-Id.

export type ListingStatus = "published" | "archived" | "withdrawn";
export type LocationKind = "pickup" | "online";

export type ListingPage = {
  id: number;
  hub: { id: number; name: string } | null;
  kind: AnnouncementKind;
  kind_label: string;
  status: ListingStatus;
  validated: boolean;
  title: string;
  price: { semos: string | null; donation: string | null };
  location: string;
  online: boolean;
  stock: string;
  description_html: string | null;
  photos: { id: number; url: string }[];
  author: { id: number; name: string; initials: string; avatar_url: string | null; directory_url: string };
  mine: boolean;
  withdrawal_reason: string | null;
  reward: string | null;
  moderator: boolean;
  // Its author, or an admin of its hub.
  can_edit: boolean;
  can_request: boolean;
  // « Je prends », for someone else's published listing (null otherwise).
  request: ListingRequest | null;
};

export type ListingRequest = {
  booked: string[];
  open_order: { id: number; text: string } | null;
  sold_out: boolean;
  rental: boolean;
  today: string;
  max_quantity: number;
  payment_kinds: { value: "semos" | "donation"; label: string }[];
  seller_first_name: string;
  message_label: string;
  message_placeholder: string;
  hint: string;
};

export type ListingValues = {
  id: number;
  hub_id: number;
  kind: AnnouncementKind;
  title: string;
  status: ListingStatus;
  description_html: string;
  price_semos: string;
  donation_euros: string;
  unit: string;
  unlimited: boolean;
  stock: number | null;
  location_kind: LocationKind;
  location: string;
  validated: boolean;
  mine: boolean;
  author_name: string;
  photos: { id: number; url: string }[];
};

export type ListingForm = {
  hubs: { id: number; name: string }[];
  default_hub_id: number | null;
  kinds: { value: AnnouncementKind; label: string }[];
  max_photos: number;
  max_photo_bytes: number;
  photo_types: string[];
  listing: ListingValues | null;
};

export type ListingInput = {
  hub_id?: number | null;
  kind: AnnouncementKind;
  title: string;
  description: string;
  price_semos: string;
  donation_euros: string;
  unit: string;
  unlimited: boolean;
  stock: string;
  location_kind: LocationKind;
  location: string;
  forest_garden_pledge: boolean;
  photos: string[];
  remove_photo_ids: number[];
};

export type ListingSaved = { id: number; message: string };
export type ListingStatusChanged = { id: number; status: ListingStatus; message: string };

const key = (id: number) => ["my-marketplace-listing", id] as const;

export function useMarketplaceListing(id: number) {
  return useQuery<ListingPage>({
    queryKey: key(id),
    queryFn: ({ signal }) =>
      api<{ marketplace_listing_page: ListingPage }>(`/my/marketplace/listings/${id}`, { signal }).then((r) => r.marketplace_listing_page),
    enabled: Number.isInteger(id) && id > 0,
  });
}

// `id` null: the empty form to publish a new listing.
export function useMarketplaceListingForm(id: number | null) {
  return useQuery<ListingForm>({
    queryKey: ["my-marketplace-listing-form", id ?? "new"],
    queryFn: ({ signal }) =>
      api<{ marketplace_listing_form: ListingForm }>(id ? `/my/marketplace/listings/${id}/edit` : "/my/marketplace/listings/new", { signal }).then(
        (r) => r.marketplace_listing_form,
      ),
    // The form starts from the server's values once: a refetch never wipes what is typed.
    staleTime: Infinity,
    gcTime: 0,
  });
}

export function useSaveListing(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (input: ListingInput) =>
      api<{ marketplace_listing: ListingSaved }>(id ? `/my/marketplace/listings/${id}` : "/my/marketplace/listings", {
        method: id ? "PATCH" : "POST",
        body: input,
      }).then((r) => r.marketplace_listing),
    onSuccess: (saved) => {
      void client.invalidateQueries({ queryKey: ["my-marketplace"] });
      void client.invalidateQueries({ queryKey: key(saved.id) });
    },
  });
}

export function useListingStatus(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (gesture: "archive" | "republish") =>
      api<{ marketplace_listing: ListingStatusChanged }>(`/my/marketplace/listings/${id}/${gesture}`, { method: "PATCH" }).then(
        (r) => r.marketplace_listing,
      ),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-marketplace"] });
      void client.invalidateQueries({ queryKey: key(id) });
    },
  });
}
