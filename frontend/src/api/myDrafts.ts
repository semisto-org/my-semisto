import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { HubRef } from "./myTasks";

// « Mes brouillons », tous hubs fusionnés (app/models/mes_brouillons.rb). Les
// gestes passent par l'API des brouillons, avec le hub de la ligne.

export type MonBrouillon = {
  id: number;
  kind: "message" | "document";
  title: string | null;
  extrait: string | null;
  hub_id: number;
  publish_at: string | null;
  scheduled: boolean;
  updated_at: string;
  shared: boolean;
  destination: { project_id: number | null; project: string | null; place: string } | null;
  // true : le composeur v2 de son genre le rouvre ; sinon l'éditeur v1.
  v2: boolean;
  url: string;
};
export type MesBrouillons = { hubs: HubRef[]; brouillons: MonBrouillon[] };

const cle = ["mes-brouillons"] as const;

export function useMesBrouillons() {
  return useQuery({
    queryKey: cle,
    queryFn: ({ signal }) => api<{ my_drafts: MesBrouillons }>("/my/drafts", { signal }).then((r) => r.my_drafts),
  });
}

function useGeste<V>(appel: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () =>
      Promise.all([cle, ["brouillons"], ["project-messages"]].map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useSupprimerBrouillon() {
  return useGeste((b: { id: number; hubId: number }) => api(`/drafts/${b.id}`, { method: "DELETE", hubId: b.hubId }));
}

// Défaire la programmation : il reste un brouillon (ISC-159).
export function useDeprogrammerBrouillon() {
  return useGeste((b: { id: number; hubId: number }) => api(`/drafts/${b.id}/unschedule`, { method: "POST", hubId: b.hubId }));
}

// Publier depuis la liste, comme le bouton « Publier » de la v1 (`Draft#publish!`).
// Refus : needs_destination, destination_gone, 404 quand le brouillon a disparu.
export function usePublierBrouillon() {
  return useGeste((b: { id: number; hubId: number }) => api(`/drafts/${b.id}/publish`, { method: "POST", hubId: b.hubId }));
}
