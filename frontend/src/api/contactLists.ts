import {
  keepPreviousData,
  useMutation,
  useQuery,
  useQueryClient,
} from "@tanstack/react-query";
import { api } from "./client";

// The network lists of the CRM (lot 3, 2026-12-24): GET /my/contact-lists and
// a list's members, with their commune on a map. Types follow the OpenAPI entry.

export type ListColor =
  | "lime"
  | "brown"
  | "navy"
  | "orange"
  | "slate"
  | "red"
  | "green"
  | "plum";
export type ContactListSummary = {
  id: number;
  name: string;
  description: string;
  color: ListColor;
  skills: string[];
  count: number;
  url: string;
};
export type ContactLists = {
  admin: boolean;
  colors: ListColor[];
  lists: ContactListSummary[];
};
export type ListEntry = {
  id: number;
  skills: string[];
  note: string;
  contact: { id: number; name: string; url: string; person: boolean };
  organisation: { id: number; name: string; role: string | null } | null;
  city: string | null;
  province: string | null;
  point: [number, number] | null;
  km: number | null;
};
export type ContactListPage = {
  list: ContactListSummary;
  admin: boolean;
  provinces: string[];
  rows: ListEntry[];
  request: {
    id: number;
    title: string;
    contact: string;
    point: [number, number] | null;
  } | null;
  requests: { id: number; title: string; contact: string }[];
};
export type ListFields = Partial<{
  name: string;
  description: string;
  color: ListColor;
  skills: string[];
}>;

// The dot of a list, the same in the lens, on the cards and on the map.
export const LIST_COLORS: Record<ListColor, string> = {
  lime: "#a3b52b",
  brown: "#8a5a2b",
  navy: "#2d4a6b",
  orange: "#e8a33a",
  slate: "#6b6f8a",
  red: "#b8352a",
  green: "#3f7d4e",
  plum: "#7a4f7f",
};

const ROOT = ["contacts", "lists"] as const;

export const useContactLists = (enabled = true) =>
  useQuery<ContactLists>({
    queryKey: [...ROOT, "all"],
    enabled,
    queryFn: ({ signal }) =>
      api<{ contact_lists: ContactLists }>("/my/contact-lists", {
        signal,
      }).then((r) => r.contact_lists),
  });

export const useContactList = (id: number, params: URLSearchParams) => {
  const query = params.toString();
  return useQuery<ContactListPage>({
    queryKey: [...ROOT, "one", id, query],
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) =>
      api<{ contact_list: ContactListPage }>(
        `/my/contact-lists/${id}${query ? `?${query}` : ""}`,
        { signal },
      ).then((r) => r.contact_list),
  });
};

function useListGesture<V, R>(send: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: send,
    onSuccess: () => void client.invalidateQueries({ queryKey: ROOT }),
  });
}

export const useCreateList = () =>
  useListGesture((f: ListFields) =>
    api<{ contact_list: ContactListSummary }>("/my/contact-lists", {
      method: "POST",
      body: f,
    }),
  );
export const useUpdateList = (id: number) =>
  useListGesture((f: ListFields) =>
    api<{ contact_list: ContactListSummary }>(`/my/contact-lists/${id}`, {
      method: "PATCH",
      body: f,
    }),
  );
export const useDeleteList = (id: number) =>
  useListGesture(() =>
    api<unknown>(`/my/contact-lists/${id}`, { method: "DELETE" }),
  );
export const useAddEntry = (id: number) =>
  useListGesture((v: { contact_id: number; skills: string[]; note: string }) =>
    api<{ entry: ListEntry }>(`/my/contact-lists/${id}/entries`, {
      method: "POST",
      body: v,
    }),
  );
export const useUpdateEntry = (id: number) =>
  useListGesture((v: { entry_id: number; skills: string[]; note: string }) =>
    api<{ entry: ListEntry }>(`/my/contact-lists/${id}/entries/${v.entry_id}`, {
      method: "PATCH",
      body: { skills: v.skills, note: v.note },
    }),
  );
export const useRemoveEntry = (id: number) =>
  useListGesture((entryId: number) =>
    api<unknown>(`/my/contact-lists/${id}/entries/${entryId}`, {
      method: "DELETE",
    }),
  );

export function useProposeToRequest() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { request_id: number; contact_id: number }) =>
      api<{ proposed: boolean }>(
        `/my/contact-requests/${v.request_id}/propose`,
        { method: "POST", body: { contact_id: v.contact_id } },
      ),
    onSuccess: () =>
      void client.invalidateQueries({ queryKey: ["contacts", "relationship"] }),
  });
}
