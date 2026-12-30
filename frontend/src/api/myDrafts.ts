import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { HubRef } from "./myTasks";

// « Mes brouillons », tous hubs fusionnés (app/models/mes_brouillons.rb). Les
// gestes passent par l'API des brouillons, avec le hub de la ligne.

export type MyDraft = {
  id: number;
  kind: "message" | "document";
  title: string | null;
  extrait: string | null;
  hub_id: number;
  publish_at: string | null;
  scheduled: boolean;
  updated_at: string;
  shared: boolean;
  // L'adresse de relecture (page React), seulement une fois le lien demandé.
  share_url: string | null;
  destination: { project_id: number | null; project: string | null; place: string } | null;
  // true : le composeur v2 de son genre le rouvre ; sinon l'éditeur v1.
  v2: boolean;
  url: string;
};
export type MyDrafts = { hubs: HubRef[]; brouillons: MyDraft[] };

const key = ["mes-brouillons"] as const;

export function useMyDrafts() {
  return useQuery({
    queryKey: key,
    queryFn: ({ signal }) => api<{ my_drafts: MyDrafts }>("/my/drafts", { signal }).then((r) => r.my_drafts),
  });
}

function useAction<V, R = unknown>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () =>
      Promise.all([key, ["brouillons"], ["project-messages"]].map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useDeleteDraft() {
  return useAction((b: { id: number; hubId: number }) => api(`/drafts/${b.id}`, { method: "DELETE", hubId: b.hubId }));
}

// Défaire la programmation : il reste un brouillon (ISC-159).
export function useUnscheduleDraft() {
  return useAction((b: { id: number; hubId: number }) => api(`/drafts/${b.id}/unschedule`, { method: "POST", hubId: b.hubId }));
}

// Publier depuis la liste, comme le bouton « Publier » de la v1 (`Draft#publish!`).
// Refus : needs_destination, destination_gone, 404 quand le brouillon a disparu.
export function usePublishDraft() {
  return useAction((b: { id: number; hubId: number }) => api(`/drafts/${b.id}/publish`, { method: "POST", hubId: b.hubId }));
}

// Donner à relire : le jeton naît sur ce geste, le même lien est redonné ensuite.
export function useShareDraft() {
  return useAction((b: { id: number; hubId: number }) =>
    api<{ url: string }>(`/drafts/${b.id}/share`, { method: "POST", hubId: b.hubId }),
  );
}

// Un brouillon donné à relire, lu par son jeton (lecture seule). 404 : jeton
// inconnu ou projet de destination que je ne vois pas, sans distinction.
export type SharedDraft = {
  id: number;
  kind: "message" | "document";
  title: string | null;
  body_html: string;
  author: string;
  destination: { id: number; title: string; project_id: number; project: string };
  updated_at: string;
};

export function useSharingDraft(token: string, hubId: number | null) {
  return useQuery({
    queryKey: ["brouillon-partage", token, hubId],
    retry: false,
    queryFn: ({ signal }) =>
      api<{ draft: SharedDraft }>(`/drafts/shared/${encodeURIComponent(token)}`, { signal, hubId }).then((r) => r.draft),
  });
}
