import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Le réseau des hubs (v1 /network/hubs), superadmins seulement : un hub par
// ligne et ses agrégats (jamais le contenu d'un hub), l'état de la boucle de
// fabrication du Builder, la fiche d'un hub, et le provisioning d'un hub neuf
// par le même `Hub.provision!` que la v1.

export type StatsDuHub = {
  active_members: number;
  active_projects: number;
  recordings_last_30d: number;
  nova_tokens: number;
  storage_bytes: number;
};

export type HubDuReseau = {
  id: number;
  name: string;
  slug: string;
  default_locale: string;
  country: string | null;
  currency: string;
  created_at: string;
  stats: StatsDuHub;
};

export type Reseau = { hubs: HubDuReseau[]; github: { configured: boolean; repo: string } };

export type NouveauHub = {
  name: string;
  slug: string;
  default_locale: string;
  country: string;
  currency: string;
  admin_email: string;
  admin_name: string;
};

export const reseauQueryKey = ["network", "hubs"] as const;

export function useReseau() {
  return useQuery<Reseau>({ queryKey: reseauQueryKey, queryFn: ({ signal }) => api<Reseau>("/hubs", { signal }) });
}

export function useHubDuReseau(id: string | undefined) {
  return useQuery<HubDuReseau>({
    queryKey: [...reseauQueryKey, id],
    queryFn: ({ signal }) => api<{ hub: HubDuReseau }>(`/hubs/${id}`, { signal }).then((r) => r.hub),
    enabled: !!id,
  });
}

export function useCreerHub() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hub: NouveauHub) => api<{ hub: HubDuReseau }>("/hubs", { method: "POST", body: { hub } }).then((r) => r.hub),
    onSuccess: () => client.invalidateQueries({ queryKey: reseauQueryKey }),
  });
}
