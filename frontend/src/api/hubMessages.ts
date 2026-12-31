import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { MessageCategory, TableMessage } from "./projectMessages";
import type { ProposedCategory, ProjectMessage } from "./projectMessage";

// La section « Discussions » du collectif, hors projet (app/models/collective_messages.rb,
// collective_message.rb, MyHubMessagesController). Tout membre actif la lit et y
// publie ; un message peut être restreint à des groupes. Publier prévient toujours
// toute l'audience : ni choix « prévenir », ni brouillon, ni note vocale.
// GET /api/v1/my/hub_messages, /new, /:id ; POST, PATCH ; POST/DELETE /:id/pin ; POST /import.

export type HubGroup = { id: number; name: string; mine: boolean };
export type MessageGroup = { id: number; name: string };

export type OnlineCollectiveMessage = TableMessage & { groups: MessageGroup[] };

export type CollectiveMessages = {
  project: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean; collective: true };
  table: { id: number; title: string };
  admin: boolean;
  archives: boolean;
  categories: { id: number; label: string }[];
  groups: HubGroup[];
  messages: OnlineCollectiveMessage[];
};

export type CollectiveMessage = Omit<ProjectMessage, "message" | "edit"> & {
  admin: boolean;
  message: ProjectMessage["message"] & { groups: MessageGroup[] };
  edit: (NonNullable<ProjectMessage["edit"]> & { groups: HubGroup[] }) | null;
};

export type CollectiveComposer = {
  project: CollectiveMessages["project"];
  board: { id: number; title: string };
  categories: ProposedCategory[];
  groups: HubGroup[];
  active_members: number;
};

export const hubMessagesKey = ["hub-messages"] as const;
export const hubMessageKey = (id: number) => ["hub-message", id] as const;

export function useCollectiveMessages({ q = "", archives = false }: { q?: string; archives?: boolean } = {}) {
  const query = new URLSearchParams();
  if (q.trim()) query.set("q", q.trim());
  if (archives) query.set("archived", "1");
  const continuation = query.toString() ? `?${query.toString()}` : "";
  return useQuery<CollectiveMessages>({
    queryKey: [...hubMessagesKey, q.trim(), archives],
    queryFn: ({ signal }) => api<{ hub_messages: CollectiveMessages }>(`/my/hub_messages${continuation}`, { signal }).then((r) => r.hub_messages),
    placeholderData: keepPreviousData,
  });
}

export function useCollectiveMessage(id: number) {
  return useQuery<CollectiveMessage>({
    queryKey: hubMessageKey(id),
    queryFn: ({ signal }) => api<{ hub_message: CollectiveMessage }>(`/my/hub_messages/${id}`, { signal }).then((r) => r.hub_message),
    enabled: Number.isInteger(id) && id > 0,
  });
}

export function useCollectiveComposer() {
  return useQuery<CollectiveComposer>({
    queryKey: ["hub-message-composer"],
    queryFn: ({ signal }) => api<{ hub_message_composer: CollectiveComposer }>("/my/hub_messages/new", { signal }).then((r) => r.hub_message_composer),
    refetchOnWindowFocus: false,
  });
}

export type CollectiveSending = { title: string; body: string; categoryId: number | null; groupIds: number[] };

export function usePublishInCollective() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: CollectiveSending) =>
      api<{ message: { id: number } }>("/my/hub_messages", {
        method: "POST",
        body: { title: m.title, body: m.body, category_id: m.categoryId, group_ids: m.groupIds },
      }),
    onSuccess: () => client.invalidateQueries({ queryKey: hubMessagesKey }),
  });
}

export function useEditCollectiveMessage(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: Partial<CollectiveSending> & { title: string }) =>
      api<{ hub_message: CollectiveMessage }>(`/my/hub_messages/${id}`, {
        method: "PATCH",
        body: {
          title: m.title,
          category_id: m.categoryId ?? null,
          ...(m.body === undefined ? {} : { body: m.body }),
          ...(m.groupIds === undefined ? {} : { group_ids: m.groupIds }),
        },
      }),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: hubMessagesKey });
      return client.invalidateQueries({ queryKey: hubMessageKey(id) });
    },
  });
}

export function usePinInCollective(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (pin: boolean) => api(`/my/hub_messages/${id}/pin`, { method: pin ? "POST" : "DELETE" }),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: hubMessagesKey });
      return client.invalidateQueries({ queryKey: hubMessageKey(id) });
    },
  });
}

// Ranger un ou plusieurs messages d'un projet dans la section (commentaires,
// lecteurs et abonnés compris). L'onglet du projet et la section se rechargent.
export function useFileInMessages(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (a: { recordingIds: number[]; hubId: number }) =>
      api<{ items: { id: number; title: string }[] }>("/my/hub_messages/import", {
        method: "POST",
        body: { recording_ids: a.recordingIds },
        hubId: a.hubId,
      }).then((r) => r.items),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: ["project-messages", projectId] });
      void client.invalidateQueries({ queryKey: hubMessagesKey });
    },
  });
}

// « Visible par : Bureau, Pépinière ». Rien quand le message est ouvert à tous.
export const visibleByInLight = (groups: MessageGroup[]) => (groups.length === 0 ? null : `Visible par : ${groups.map((g) => g.name).join(", ")}`);

export type { MessageCategory };
