import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les savoirs et dépôts GLOBAUX de Nova (v1 /network/nova_skills), hérités par
// tous les hubs. Superadmins seulement ; les écritures sont des gestes d'écran.

export type KnowNetwork = {
  id: number;
  title: string;
  usage: string | null;
  enabled: boolean;
  updated_on: string;
  body_html: string;
  // La source que l'éditeur reprend (pièces jointes décrites) ; null : le corps porte un élément qu'il ne garde pas.
  body_source_html: string | null;
};

export type NetworkUpload = { id: number; url: string; enabled: boolean; has_token: boolean };

export type NovaNetwork = { skills: KnowNetwork[]; repos: NetworkUpload[]; max_body: number };

export type KnowEntered = { title: string; usage: string; enabled: boolean; body?: string };

const KEY = ["network", "nova"] as const;

export function useNovaNetwork() {
  return useQuery<NovaNetwork>({
    queryKey: KEY,
    queryFn: ({ signal }) => api<{ network_nova: NovaNetwork }>("/network/nova_skills", { signal }).then((r) => r.network_nova),
  });
}

function useWrite<V, R>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: call, onSuccess: () => client.invalidateQueries({ queryKey: KEY }) });
}

export const useSaveKnowNetwork = () =>
  useWrite<{ id: number | null; fields: KnowEntered }, { nova_skill: KnowNetwork }>(({ id, fields }) =>
    id
      ? api(`/network/nova_skills/${id}`, { method: "PATCH", body: { nova_skill: fields } })
      : api("/network/nova_skills", { method: "POST", body: { nova_skill: fields } }),
  );

export const useRemoveKnowNetwork = () => useWrite<number, unknown>((id) => api(`/network/nova_skills/${id}`, { method: "DELETE" }));

export const useAddNetworkUpload = () =>
  useWrite<{ repo_url: string; access_token: string }, unknown>((v) => api("/network/nova_skill_repos", { method: "POST", body: { nova_skill_repo: v } }));

export const useRemoveNetworkUpload = () => useWrite<number, unknown>((id) => api(`/network/nova_skill_repos/${id}`, { method: "DELETE" }));
