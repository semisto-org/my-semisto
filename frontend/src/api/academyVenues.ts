import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// Academy › Annuaire › Lieux (GET /my/academy/directory/venues…), to decide
// where an activity takes place. A fact is true, false, or null when nobody
// wrote it down yet: null is « à vérifier », never « non ».

export type Point = [number, number];

export type VenueFacts = {
  has_room: boolean | null;
  has_forest_garden: boolean | null;
  has_accommodation: boolean | null;
  has_kitchen: boolean | null;
  has_public_transport: boolean | null;
  room_details: string;
  forest_garden_details: string;
  accommodation_details: string;
  kitchen_details: string;
  public_transport_details: string;
};

export type VenueSession = { id: number; name: string; starts_on: string | null; ends_on: string | null; url: string };

export type VenueCard = VenueFacts & {
  id: number;
  name: string;
  kind: string | null;
  address: string;
  town: string | null;
  point: Point | null;
  capacity: number | null;
  pricing: string;
  cover_url: string | null;
  photos_count: number;
  upcoming_count: number;
  past_count: number;
  next_session: VenueSession | null;
};

// A session one can still choose a venue for.
export type OpenSession = VenueSession & { people: number | null; needs_accommodation: boolean; venue_id: number | null };

export type VenuePhoto = { id: number; caption: string; thumb_url: string; url: string };

export type VenueType = { id: number; name: string; color: string };

export type Venue = VenueCard & {
  country: string;
  website_url: string;
  day_notes_html: string;
  booking_contact: string;
  old_photo_urls: string[];
  photos: VenuePhoto[];
  compatible_type_ids: number[];
  history: (VenueSession & { upcoming: boolean; cancelled: boolean; people: number })[];
};

type Tabs = { onglets: Onglet[]; sous_onglets: Onglet[] };
export type VenueList = Tabs & { venues: VenueCard[]; sessions: OpenSession[]; locating: boolean };
export type VenueSheet = Tabs & { venue: Venue; types: VenueType[]; sessions: OpenSession[]; attached_sessions: number };

const DIRECTORY = "/my/academy/directory/venues";
const read = <T,>(path: string, signal: AbortSignal) => api<{ academy_venues: T }>(`${DIRECTORY}${path}`, { signal }).then((r) => r.academy_venues);

// Addresses are placed on the map in the background, one a second: while some
// are, the list is read again, for about a minute at most.
const PLACING = { every: 5000, times: 14 };

export function useVenues(enabled = true) {
  return useQuery({
    queryKey: ["academy", "venues", "list"],
    queryFn: ({ signal }) => read<VenueList>("", signal),
    refetchInterval: (q) => (q.state.data?.locating && q.state.dataUpdateCount < PLACING.times ? PLACING.every : false),
    enabled,
  });
}

export function useVenue(id: number | null, enabled = true) {
  return useQuery({
    queryKey: ["academy", "venues", id],
    queryFn: ({ signal }) => read<VenueSheet>(`/${id}`, signal),
    enabled: enabled && id !== null,
  });
}

export function useVenueTypes(enabled = true) {
  return useQuery({
    queryKey: ["academy", "venues", "types"],
    queryFn: ({ signal }) => read<{ types: VenueType[] }>("/new", signal).then((r) => r.types),
    enabled,
  });
}

export const locateAddress = (address: string, signal?: AbortSignal) =>
  api<{ point: Point | null }>(`${DIRECTORY}/geocode?address=${encodeURIComponent(address)}`, { signal }).then((r) => r.point);

// What POST and PATCH /academio/locations accept, `photos` being the whole
// list in order (a photo left out is removed).
export type PhotoWrite = { id: number; caption: string } | { image: string; caption: string };
export type VenueWrite = Partial<
  VenueFacts & {
    name: string;
    location_type: string;
    address: string;
    country: string;
    capacity: number | null;
    latitude: number;
    longitude: number;
    website_url: string;
    description: string;
    pricing: string;
    booking_contact: string;
    compatible_training_type_ids: number[];
    photos: PhotoWrite[];
  }
>;

function useVenueMutation<V, R>(mutationFn: (variables: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({ mutationFn, onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }) });
}

export const useSaveVenue = (id: number | null) =>
  useVenueMutation((body: VenueWrite) =>
    api<{ location: { id: number } }>(id === null ? "/academio/locations" : `/academio/locations/${id}`, { method: id === null ? "POST" : "PATCH", body }).then(
      (r) => r.location.id,
    ),
  );

export const useAddVenuePhoto = (id: number) =>
  useVenueMutation((body: { image: string; caption: string }) => api(`/academio/locations/${id}/photos`, { method: "POST", body }));

export function useDeleteVenue(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/academio/locations/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: ["academy", "venues", id] });
      return client.invalidateQueries({ queryKey: ["academy"] });
    },
  });
}

export const useSetSessionVenue = () =>
  useVenueMutation(({ session, venue }: { session: number; venue: number | null }) =>
    api(`/projects/${session}/training`, { method: "PATCH", body: { training_location_id: venue } }),
  );
