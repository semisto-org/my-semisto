import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Le réseau des hubs (v1 /network/hubs), superadmins seulement : un hub par
// ligne et ses agrégats (jamais le contenu d'un hub), la fiche d'un hub, et le provisioning d'un hub neuf
// par le même `Hub.provision!` que la v1.

export type HubStats = {
  active_members: number;
  active_projects: number;
  recordings_last_30d: number;
  nova_tokens: number;
  storage_bytes: number;
};

export type NetworkHub = {
  id: number;
  name: string;
  slug: string;
  default_locale: string;
  country: string | null;
  currency: string;
  created_at: string;
  stats: HubStats;
};

export type Network = { hubs: NetworkHub[] };

export type NewHub = {
  name: string;
  slug: string;
  default_locale: string;
  country: string;
  currency: string;
  admin_email: string;
  admin_name: string;
};

export const queryNetworkKey = ["network", "hubs"] as const;

export function useNetwork() {
  return useQuery<Network>({ queryKey: queryNetworkKey, queryFn: ({ signal }) => api<Network>("/hubs", { signal }) });
}

export function useNetworkHub(id: string | undefined) {
  return useQuery<NetworkHub>({
    queryKey: [...queryNetworkKey, id],
    queryFn: ({ signal }) => api<{ hub: NetworkHub }>(`/hubs/${id}`, { signal }).then((r) => r.hub),
    enabled: !!id,
  });
}

export function useCreateHub() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hub: NewHub) => api<{ hub: NetworkHub }>("/hubs", { method: "POST", body: { hub } }).then((r) => r.hub),
    onSuccess: () => client.invalidateQueries({ queryKey: queryNetworkKey }),
  });
}
