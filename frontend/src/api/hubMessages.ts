import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { CategorieMessage, MessageDuTableau } from "./projectMessages";
import type { CategorieProposee, MessageDuProjet } from "./projectMessage";

// La section « Discussions » du collectif, hors projet (app/models/messages_du_collectif.rb,
// message_du_collectif.rb, MyHubMessagesController). Tout membre actif la lit et y
// publie ; un message peut être restreint à des groupes. Publier prévient toujours
// toute l'audience : ni choix « prévenir », ni brouillon, ni note vocale.
// GET /api/v1/my/hub_messages, /new, /:id ; POST, PATCH ; POST/DELETE /:id/pin ; POST /import.

export type GroupeDuHub = { id: number; name: string; mien: boolean };
export type GroupeDuMessage = { id: number; name: string };

export type MessageDuCollectifEnLigne = MessageDuTableau & { groupes: GroupeDuMessage[] };

export type MessagesDuCollectif = {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean; collectif: true };
  tableau: { id: number; title: string };
  admin: boolean;
  archives: boolean;
  categories: { id: number; label: string }[];
  groupes: GroupeDuHub[];
  messages: MessageDuCollectifEnLigne[];
};

export type MessageDuCollectif = Omit<MessageDuProjet, "message" | "edit"> & {
  admin: boolean;
  message: MessageDuProjet["message"] & { groupes: GroupeDuMessage[] };
  edit: (NonNullable<MessageDuProjet["edit"]> & { groupes: GroupeDuHub[] }) | null;
};

export type ComposeurDuCollectif = {
  projet: MessagesDuCollectif["projet"];
  board: { id: number; title: string };
  categories: CategorieProposee[];
  groupes: GroupeDuHub[];
  membres_actifs: number;
};

export const hubMessagesKey = ["hub-messages"] as const;
export const hubMessageKey = (id: number) => ["hub-message", id] as const;

export function useMessagesDuCollectif({ q = "", archives = false }: { q?: string; archives?: boolean } = {}) {
  const requete = new URLSearchParams();
  if (q.trim()) requete.set("q", q.trim());
  if (archives) requete.set("archives", "1");
  const suite = requete.toString() ? `?${requete.toString()}` : "";
  return useQuery<MessagesDuCollectif>({
    queryKey: [...hubMessagesKey, q.trim(), archives],
    queryFn: ({ signal }) => api<{ hub_messages: MessagesDuCollectif }>(`/my/hub_messages${suite}`, { signal }).then((r) => r.hub_messages),
    placeholderData: keepPreviousData,
  });
}

export function useMessageDuCollectif(id: number) {
  return useQuery<MessageDuCollectif>({
    queryKey: hubMessageKey(id),
    queryFn: ({ signal }) => api<{ hub_message: MessageDuCollectif }>(`/my/hub_messages/${id}`, { signal }).then((r) => r.hub_message),
    enabled: Number.isInteger(id) && id > 0,
  });
}

export function useComposeurDuCollectif() {
  return useQuery<ComposeurDuCollectif>({
    queryKey: ["hub-message-composer"],
    queryFn: ({ signal }) => api<{ hub_message_composer: ComposeurDuCollectif }>("/my/hub_messages/new", { signal }).then((r) => r.hub_message_composer),
    refetchOnWindowFocus: false,
  });
}

export type EnvoiDuCollectif = { title: string; body: string; categoryId: number | null; groupIds: number[] };

export function usePublierDansLeCollectif() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: EnvoiDuCollectif) =>
      api<{ message: { id: number } }>("/my/hub_messages", {
        method: "POST",
        body: { title: m.title, body: m.body, category_id: m.categoryId, group_ids: m.groupIds },
      }),
    onSuccess: () => client.invalidateQueries({ queryKey: hubMessagesKey }),
  });
}

export function useModifierMessageDuCollectif(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: Partial<EnvoiDuCollectif> & { title: string }) =>
      api<{ hub_message: MessageDuCollectif }>(`/my/hub_messages/${id}`, {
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

export function useEpinglerDansLeCollectif(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (epingler: boolean) => api(`/my/hub_messages/${id}/pin`, { method: epingler ? "POST" : "DELETE" }),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: hubMessagesKey });
      return client.invalidateQueries({ queryKey: hubMessageKey(id) });
    },
  });
}

// Ranger un ou plusieurs messages d'un projet dans la section (commentaires,
// lecteurs et abonnés compris). L'onglet du projet et la section se rechargent.
export function useRangerDansLesMessages(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (a: { recordingIds: number[]; hubId: number }) =>
      api<{ items: { id: number; title: string }[] }>("/my/hub_messages/import", {
        method: "POST",
        body: { recording_ids: a.recordingIds },
        hubId: a.hubId,
      }).then((r) => r.items),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: ["project-messages", projetId] });
      void client.invalidateQueries({ queryKey: hubMessagesKey });
    },
  });
}

// « Visible par : Bureau, Pépinière ». Rien quand le message est ouvert à tous.
export const visibleParEnClair = (groupes: GroupeDuMessage[]) => (groupes.length === 0 ? null : `Visible par : ${groupes.map((g) => g.name).join(", ")}`);

export type { CategorieMessage };
