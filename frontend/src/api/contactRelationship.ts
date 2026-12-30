import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// The « Relation » tab of a contact's card (CRM lot 1, 2026-12-24):
// GET /my/contacts/:id/relationship and its gestures. Types follow the OpenAPI entry.

export type RelationshipPerson = {
  id: number;
  name: string;
  short_name: string;
  handle: string;
};
export type InteractionKind =
  | "call"
  | "meeting"
  | "email"
  | "visit"
  | "linkedin"
  | "note";

export type FeedInteraction = {
  id: string;
  interaction_id: number;
  type: "interaction";
  kind: InteractionKind;
  at: string;
  author: RelationshipPerson | null;
  body_html: string;
  body_source_html: string;
  mine: boolean;
  automatic: false;
};
export type FeedEmail = {
  id: string;
  type: "email";
  at: string | null;
  title: string | null;
  snippet: string | null;
  mailbox: string | null;
  messages: number;
  url: string;
  automatic: true;
};
export type FeedRegistration = {
  id: string;
  type: "registration";
  at: string;
  title: string;
  url: string;
  from: string | null;
  status: string;
  automatic: true;
};
export type FeedCreated = {
  id: string;
  type: "created";
  at: string;
  automatic: true;
};
export type FeedRequest = {
  id: string;
  type: "request";
  at: string;
  request_id: number;
  title: string;
  status: string;
  status_label: string;
  pole: { id: number; key: string | null; label: string } | null;
  owner: RelationshipPerson | null;
  url: string;
  automatic: true;
};
export type FeedItem =
  | FeedInteraction
  | FeedEmail
  | FeedRegistration
  | FeedRequest
  | FeedCreated;

export type NextAction = {
  id: number;
  title: string;
  done: boolean;
  due_on: string | null;
  url: string;
  place: string | null;
  assignee: RelationshipPerson | null;
  created_at: string;
};

export type Relationship = {
  contact: { id: number; first_name: string; person: boolean };
  referent: RelationshipPerson | null;
  people: RelationshipPerson[];
  me: number;
  organisations: {
    id: number;
    name: string;
    url: string;
    logo_url: string | null;
    role: string | null;
    people: number;
  }[];
  tasks: NextAction[];
  feed: FeedItem[];
  kinds: InteractionKind[];
  sources: { mail: boolean; academy: boolean };
};

export type TaskPlace = {
  value: string;
  name: string | null;
  kind: "mine" | "collective" | "project";
};
export type NextActionFields = {
  title: string;
  place: string;
  due_on: string;
  assignee_id: number | null;
};

export const relationshipKey = (id: number) =>
  ["contacts", "relationship", id] as const;

export const useRelationship = (id: number, enabled = true) =>
  useQuery({
    queryKey: relationshipKey(id),
    enabled,
    queryFn: ({ signal }) =>
      api<{ contact_relationship: Relationship }>(
        `/my/contacts/${id}/relationship`,
        { signal },
      ).then((r) => r.contact_relationship),
  });

function useRelationshipChange<T, R>(
  id: number,
  run: (fields: T) => Promise<R>,
) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: run,
    onSuccess: () =>
      client.invalidateQueries({ queryKey: relationshipKey(id) }),
  });
}

export type InteractionFields = {
  kind: InteractionKind;
  occurred_at: string;
  body: string;
};

export const useNoteInteraction = (id: number) =>
  useRelationshipChange(id, (fields: InteractionFields) =>
    api<{ interaction: FeedInteraction }>(`/my/contacts/${id}/interactions`, {
      method: "POST",
      body: fields,
    }),
  );

export const useCorrectInteraction = (id: number) =>
  useRelationshipChange(
    id,
    ({
      interaction,
      ...fields
    }: Partial<InteractionFields> & { interaction: number }) =>
      api<{ interaction: FeedInteraction }>(
        `/my/contacts/${id}/interactions/${interaction}`,
        { method: "PATCH", body: fields },
      ),
  );

export const useRemoveInteraction = (id: number) =>
  useRelationshipChange(id, (interaction: number) =>
    api(`/my/contacts/${id}/interactions/${interaction}`, { method: "DELETE" }),
  );

export const useSetReferent = (id: number) =>
  useRelationshipChange(id, (userId: number | null) =>
    api(`/my/contacts/${id}/referent`, {
      method: "PATCH",
      body: { user_id: userId },
    }),
  );

export const useSetRole = (id: number) =>
  useRelationshipChange(
    id,
    ({ organisation, role }: { organisation: number; role: string }) =>
      api<{ role: string | null }>(
        `/my/contacts/${id}/organisations/${organisation}`,
        { method: "PATCH", body: { role } },
      ),
  );

export const useCompleteNextAction = (id: number) =>
  useRelationshipChange(id, (task: number) =>
    api<{ task: NextAction }>(`/my/contacts/${id}/tasks/${task}/done`, {
      method: "POST",
    }),
  );

export const useCreateNextAction = (id: number) =>
  useRelationshipChange(id, (fields: NextActionFields) =>
    api<{ task: NextAction }>(`/my/contacts/${id}/tasks`, {
      method: "POST",
      body: fields,
    }).then((r) => r.task),
  );

export const useTaskPlaces = () =>
  useQuery({
    queryKey: ["contacts", "task-places"],
    queryFn: ({ signal }) =>
      api<{ places: TaskPlace[] }>("/my/contacts/task-places", { signal }).then(
        (r) => r.places,
      ),
  });

export const useTaskPeople = (place: string) =>
  useQuery({
    queryKey: ["contacts", "task-people", place],
    enabled: place !== "mine",
    queryFn: ({ signal }) =>
      api<{ people: { id: number; name: string }[] }>(
        `/my/contacts/task-people?place=${encodeURIComponent(place)}`,
        { signal },
      ).then((r) => r.people),
  });

// « Où en est-on » by Nova (CRM lot 4, 2026-12-24): asked by a person, read again by people.
export type NovaSummary = {
  state: "working" | "ready" | "failed" | null;
  body?: string | null;
  at?: string;
  asker?: {
    id: number;
    name: string;
    short_name: string;
    handle: string;
  } | null;
  outdated?: boolean;
  available: boolean;
};

const novaKey = (id: number) => ["contacts", "nova-summary", id] as const;

export const useNovaSummary = (id: number) =>
  useQuery({
    queryKey: novaKey(id),
    queryFn: ({ signal }) =>
      api<{ nova_summary: NovaSummary }>(`/my/contacts/${id}/nova-summary`, {
        signal,
      }).then((r) => r.nova_summary),
    // While she writes, the card asks again every few seconds.
    refetchInterval: (q) => (q.state.data?.state === "working" ? 3000 : false),
  });

export function useAskNovaSummary(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () =>
      api<{ nova_summary: NovaSummary }>(`/my/contacts/${id}/nova-summary`, {
        method: "POST",
      }).then((r) => r.nova_summary),
    onSuccess: (s) => client.setQueryData(novaKey(id), s),
  });
}
