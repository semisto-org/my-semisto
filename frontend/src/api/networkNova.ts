import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les savoirs et dépôts GLOBAUX de Nova (v1 /network/nova_skills), hérités par
// tous les hubs. Superadmins seulement ; les écritures sont des gestes d'écran.

export type SavoirReseau = {
  id: number;
  title: string;
  usage: string | null;
  enabled: boolean;
  updated_on: string;
  body_html: string;
  // La source que l'éditeur reprend (pièces jointes décrites) ; null : le corps porte un élément qu'il ne garde pas.
  body_source_html: string | null;
};

export type DepotReseau = { id: number; url: string; enabled: boolean; has_token: boolean };

export type NovaReseau = { skills: SavoirReseau[]; repos: DepotReseau[]; max_body: number };

export type SavoirSaisi = { title: string; usage: string; enabled: boolean; body?: string };

const KEY = ["network", "nova"] as const;

export function useNovaReseau() {
  return useQuery<NovaReseau>({
    queryKey: KEY,
    queryFn: ({ signal }) => api<{ network_nova: NovaReseau }>("/network/nova_skills", { signal }).then((r) => r.network_nova),
  });
}

function useEcrire<V, R>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: appel, onSuccess: () => client.invalidateQueries({ queryKey: KEY }) });
}

export const useEnregistrerSavoirReseau = () =>
  useEcrire<{ id: number | null; fields: SavoirSaisi }, { nova_skill: SavoirReseau }>(({ id, fields }) =>
    id
      ? api(`/network/nova_skills/${id}`, { method: "PATCH", body: { nova_skill: fields } })
      : api("/network/nova_skills", { method: "POST", body: { nova_skill: fields } }),
  );

export const useRetirerSavoirReseau = () => useEcrire<number, unknown>((id) => api(`/network/nova_skills/${id}`, { method: "DELETE" }));

export const useAjouterDepotReseau = () =>
  useEcrire<{ repo_url: string; access_token: string }, unknown>((v) => api("/network/nova_skill_repos", { method: "POST", body: { nova_skill_repo: v } }));

export const useRetirerDepotReseau = () => useEcrire<number, unknown>((id) => api(`/network/nova_skill_repos/${id}`, { method: "DELETE" }));
