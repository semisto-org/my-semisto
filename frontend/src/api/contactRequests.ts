import {
  keepPreviousData,
  useMutation,
  useQuery,
  useQueryClient,
} from "@tanstack/react-query";
import { api } from "./client";
import type { RelationshipPerson } from "./contactRelationship";

// The requests of the CRM (lot 2, 2026-12-24): GET /my/contact-requests,
// « À relancer » and the gestures on a request. Types follow the OpenAPI entry.

export type RequestStatus =
  | "new"
  | "first_contact"
  | "offer_sent"
  | "won"
  | "lost"
  | "dropped";
export type RequestView = "open" | "won" | "closed" | "all";
export type RequestPole = { id: number; key: string | null; label: string };
export type Choice = { value: string; label: string };

export type ContactRequestRow = {
  id: number;
  title: string;
  status: RequestStatus;
  origin: string;
  pole: RequestPole | null;
  amount_cents: number | null;
  contact: { id: number; name: string; url: string; person: boolean };
  organisation: { id: number; name: string; role: string | null } | null;
  owner: RelationshipPerson | null;
  interested: RelationshipPerson[];
  interested_by_me: boolean;
  offer_sent_at: string | null;
  follow_up_on: string | null;
  follow_up_due: boolean;
  days_without_news: number | null;
  reminded_at: string | null;
  loss_reason: string | null;
  created_at: string;
  closed_at: string | null;
};
export type Exchange = {
  id: number;
  kind: string;
  at: string;
  author: RelationshipPerson | null;
  text: string;
};
export type ContactRequestDetail = ContactRequestRow & {
  exchanges: Exchange[];
};

export type RequestOptions = {
  statuses: Choice[];
  origins: Choice[];
  poles: RequestPole[];
  people: RelationshipPerson[];
  me: number;
};
export type RequestList = {
  view: RequestView;
  counts: Record<RequestView, number>;
  follow_ups: number;
  rows: ContactRequestRow[];
  options: RequestOptions;
};
export type FollowUps = {
  mine: number;
  all: number;
  rows: ContactRequestRow[];
  postpone_days: number[];
};

export type RequestFields = Partial<{
  contact_id: number;
  title: string;
  status: RequestStatus;
  origin: string;
  pole_id: number | null;
  owner_id: number | null;
  amount_cents: number | null;
  loss_reason: string;
}>;

const ROOT = ["contacts", "requests"] as const;

export const useRequests = (params: URLSearchParams, enabled = true) => {
  const query = params.toString();
  return useQuery<RequestList>({
    queryKey: [...ROOT, "list", query],
    enabled,
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) =>
      api<{ contact_requests: RequestList }>(
        `/my/contact-requests${query ? `?${query}` : ""}`,
        { signal },
      ).then((r) => r.contact_requests),
  });
};

export const useFollowUps = (mine: boolean, enabled = true) =>
  useQuery<FollowUps>({
    queryKey: [...ROOT, "follow-ups", mine],
    enabled,
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) =>
      api<{ contact_follow_ups: FollowUps }>(
        `/my/contact-requests/follow-ups${mine ? "?mine=1" : ""}`,
        { signal },
      ).then((r) => r.contact_follow_ups),
  });

export const useRequest = (id: number) =>
  useQuery({
    queryKey: [...ROOT, "one", id],
    queryFn: ({ signal }) =>
      api<{ contact_request: ContactRequestDetail; options: RequestOptions }>(
        `/my/contact-requests/${id}`,
        { signal },
      ),
  });

// Every gesture reads the lists again: counts, columns and « À relancer » move together.
function useGesture<V>(
  send: (v: V) => Promise<{ contact_request: ContactRequestDetail }>,
  contactId?: () => number | undefined,
) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: send,
    onSuccess: (r) => {
      client.setQueryData(
        [...ROOT, "one", r.contact_request.id],
        (old: { options: RequestOptions } | undefined) =>
          old ? { ...old, contact_request: r.contact_request } : old,
      );
      void client.invalidateQueries({ queryKey: [...ROOT, "list"] });
      void client.invalidateQueries({ queryKey: [...ROOT, "follow-ups"] });
      void client.invalidateQueries({
        queryKey: [
          "contacts",
          "relationship",
          contactId?.() ?? r.contact_request.contact.id,
        ],
      });
    },
  });
}

export const useCreateRequest = () =>
  useGesture((fields: RequestFields) =>
    api<{ contact_request: ContactRequestDetail }>("/my/contact-requests", {
      method: "POST",
      body: fields,
    }),
  );

export const useUpdateRequest = (id: number) =>
  useGesture((fields: RequestFields) =>
    api<{ contact_request: ContactRequestDetail }>(
      `/my/contact-requests/${id}`,
      { method: "PATCH", body: fields },
    ),
  );

export const useToggleInterest = (id: number) =>
  useGesture(() =>
    api<{ contact_request: ContactRequestDetail }>(
      `/my/contact-requests/${id}/interest`,
      { method: "POST" },
    ),
  );

export const useTakeRequest = (id: number) =>
  useGesture(() =>
    api<{ contact_request: ContactRequestDetail }>(
      `/my/contact-requests/${id}/take`,
      { method: "POST" },
    ),
  );

export const useNoteFollowUp = (id: number) =>
  useGesture((v: { body: string; kind: string }) =>
    api<{ contact_request: ContactRequestDetail }>(
      `/my/contact-requests/${id}/follow-up`,
      { method: "POST", body: v },
    ),
  );

export const usePostpone = (id: number) =>
  useGesture((days: number) =>
    api<{ contact_request: ContactRequestDetail }>(
      `/my/contact-requests/${id}/postpone`,
      { method: "POST", body: { days } },
    ),
  );

// The contacts a request can be opened for: people and organisations of the
// Contacts lens, searched by what is typed.
export function searchContacts(q: string, signal: AbortSignal) {
  const one = (type: string) =>
    api<{
      contacts_liste: {
        lignes: { id: number; nom: string; ligne: string | null }[];
      };
    }>(`/my/contacts?${new URLSearchParams({ q, type })}`, { signal }).then(
      (r) =>
        r.contacts_liste.lignes
          .slice(0, 12)
          .map((l) => ({
            cle: String(l.id),
            libelle: l.ligne ? `${l.nom} (${l.ligne})` : l.nom,
          })),
    );
  return Promise.all([one("person"), one("organisation")]).then(
    ([people, organisations]) => [
      { libelle: "Personnes", options: people },
      { libelle: "Organisations", options: organisations },
    ],
  );
}

export const STATUS_LABELS: Record<RequestStatus, string> = {
  new: "Nouvelle",
  first_contact: "Premier contact fait",
  offer_sent: "Offre envoyée",
  won: "Gagnée",
  lost: "Perdue",
  dropped: "Sans suite",
};
