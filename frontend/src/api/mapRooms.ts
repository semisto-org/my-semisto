import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";
import { cleMessagerie } from "./messagerie";

// « Projets de design » in the Messagerie: the discussions of the hub's maps in
// Semisto Terranova, read and written live through our server
// (my_messaging_maps_controller.rb). Terranova says what each person may do;
// nothing is kept here.

export type Outline = { type: string; coordinates: unknown } | null;

export type MapRoom = {
  id: number;
  name: string;
  address: string | null;
  open: boolean;
  outline: Outline;
  unread: number;
  mentions: number;
  last: { author: string | null; mine: boolean; excerpt: string | null; at: string } | null;
  url: string;
};

export type MapRooms = {
  // off: the hub has no team over there. unknown_member, several_members: the
  // person's addresses name nobody of the team, or two people.
  state: "ready" | "off" | "unknown_member" | "several_members" | "unreachable";
  team?: string;
  email_unproven?: boolean;
  rooms: MapRoom[];
};

export type MapMessage = {
  id: number;
  parent_id: number | null;
  deleted: boolean;
  body: string;
  author: { id: number | null; name: string | null };
  mine: boolean;
  can_edit: boolean;
  can_delete: boolean;
  created_at: string;
  edited: boolean;
  mentions: string[];
  elements: { id: number; name: string; url: string }[];
  location: [number, number] | null;
  applause: { count: number; mine: boolean; names: string[] };
  voice: { seconds: number; peaks: number[] } | null;
  photo: { caption: string | null; video: boolean } | null;
  document: { title: string; kind: string; byte_size: number | null } | null;
  to_check_on_site: { done: boolean } | null;
};

// Someone « @ » can call on a map, by their handle.
export type MapPerson = { name: string; handle: string; agent: boolean };

// How much of a discussion reaches me, the same choice in both apps.
export type Level = "all" | "mentions" | "none";

export type MapDiscussion = {
  // files: this person may join some to a message.
  map: { id: number; name: string; open: boolean; files: boolean; url: string };
  people: MapPerson[];
  level: Level;
  last_read_at: string | null;
  older: boolean;
  messages: MapMessage[];
};

const OFF: MapRooms = { state: "off", rooms: [] };
// Another app is behind: asked less often than our own conversations.
const LIST_EVERY = 45_000;
const DISCUSSION_EVERY = 12_000;
// The links to the files are good for an hour.
const LINK_KEPT = 45 * 60_000;

const key = (hubId: number | null) => [...cleMessagerie(hubId), "maps"] as const;

export function useMapRooms(hubId: number | null, enabled = true) {
  return useQuery({
    queryKey: [...key(hubId), "list"],
    queryFn: ({ signal }) => api<{ map_rooms?: MapRooms }>("/my/messaging/maps", { signal, hubId }).then((r) => r.map_rooms ?? OFF),
    enabled,
    retry: false,
    staleTime: 15_000,
    refetchInterval: (query) => (query.state.data?.state === "off" ? false : LIST_EVERY),
  });
}

const gone = (error: unknown) => error instanceof ApiError && error.status < 500;

export function useMapDiscussion(hubId: number | null, mapId: number) {
  return useQuery({
    queryKey: [...key(hubId), "discussion", mapId],
    queryFn: ({ signal }) => api<MapDiscussion>(`/my/messaging/maps/${mapId}/messages`, { signal, hubId }),
    retry: (count, error) => !gone(error) && count < 1,
    refetchInterval: DISCUSSION_EVERY,
  });
}

export const readOlderMapMessages = (hubId: number | null, mapId: number, before: number) =>
  api<MapDiscussion>(`/my/messaging/maps/${mapId}/messages?before=${before}`, { hubId });

// Read here is read in Terranova too.
export function useReadMap(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (mapId: number) => api<void>(`/my/messaging/maps/${mapId}/read`, { method: "POST", hubId }),
    onSuccess: (_, mapId) =>
      client.setQueryData<MapRooms>(
        [...key(hubId), "list"],
        (list) => list && { ...list, rooms: list.rooms.map((room) => (room.id === mapId ? { ...room, unread: 0, mentions: 0 } : room)) },
      ),
  });
}

export function useMapLevel(hubId: number | null, mapId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (level: Level) => api<void>(`/my/messaging/maps/${mapId}/level`, { method: "PUT", body: { level }, hubId }),
    onSuccess: (_, level) => {
      client.setQueryData<MapDiscussion>([...key(hubId), "discussion", mapId], (d) => d && { ...d, level });
      void client.invalidateQueries({ queryKey: [...key(hubId), "list"] });
    },
  });
}

export type FileKind = "voice" | "photo" | "document";
export const mapFileLink = (hubId: number | null, mapId: number, messageId: number, kind: FileKind) =>
  api<{ url: string }>(`/my/messaging/maps/${mapId}/messages/${messageId}/${kind}`, { hubId }).then((r) => r.url);

export const useMapFile = (hubId: number | null, mapId: number, messageId: number, kind: FileKind) =>
  useQuery({
    queryKey: [...key(hubId), "file", mapId, messageId, kind],
    queryFn: () => mapFileLink(hubId, mapId, messageId, kind),
    staleTime: LINK_KEPT,
    refetchInterval: LINK_KEPT,
    retry: 1,
  });

// What Terranova takes with a message: files and voice notes of this size and length.
export const MAP_FILE_MAX = 50 * 1024 * 1024;
export const MAP_VOICE_MAX = 5 * 60;

// `file`, `voice`: the signed_id of a direct upload. `key`: the same when the
// same message is sent again, so that it is never written twice.
export type NewMapMessage = { body: string; parent_id: number | null; key: string; file?: string; voice?: string };

const messagesOf = (mapId: number) => `/my/messaging/maps/${mapId}/messages`;
const written = (answer: { message: MapMessage }) => answer.message;

export const writeMapMessage = (hubId: number | null, mapId: number, message: NewMapMessage) =>
  api<{ message: MapMessage }>(messagesOf(mapId), { method: "POST", hubId, body: message }).then(written);
export const editMapMessage = (hubId: number | null, mapId: number, id: number, body: string) =>
  api<{ message: MapMessage }>(`${messagesOf(mapId)}/${id}`, { method: "PATCH", hubId, body: { body } }).then(written);
export const deleteMapMessage = (hubId: number | null, mapId: number, id: number) => api<void>(`${messagesOf(mapId)}/${id}`, { method: "DELETE", hubId });
export const applaudMapMessage = (hubId: number | null, mapId: number, id: number, on: boolean) =>
  api<{ message: MapMessage }>(`${messagesOf(mapId)}/${id}/applause`, { method: on ? "POST" : "DELETE", hubId }).then(written);

// After something was written: a reading already on its way would not know of it.
export function useRereadMap(hubId: number | null, mapId: number) {
  const client = useQueryClient();
  return async () => {
    await client.cancelQueries({ queryKey: [...key(hubId), "discussion", mapId] });
    void client.invalidateQueries({ queryKey: [...key(hubId), "discussion", mapId] });
    void client.invalidateQueries({ queryKey: [...key(hubId), "list"] });
  };
}
