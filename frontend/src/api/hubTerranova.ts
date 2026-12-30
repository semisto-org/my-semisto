import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { SettingsFrame } from "./hubSettingsScreens";

// The team of Semisto Terranova linked to the hub, for its settings (admins only).

export type HubTerranova = SettingsFrame & {
  // refused: the key was replaced or cut over there.
  link: { team: string; state: "active" | "refused" | "unreachable"; connected_by: string | null; connected_at: string } | null;
};

export const useHubTerranova = (enabled: boolean) =>
  useQuery({
    queryKey: ["hub-settings", "terranova"],
    queryFn: ({ signal }) => api<{ hub_terranova: HubTerranova }>("/my/hub/settings/terranova", { signal }).then((r) => r.hub_terranova),
    enabled,
  });

function useWrite<V>(call: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    // The Messagerie gains or loses its « Projets de design ».
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: ["hub-settings"] }), client.invalidateQueries({ queryKey: ["messagerie"] })]),
  });
}

export const useConnectTerranova = () => useWrite<string>((key) => api("/hub_settings/terranova_link", { method: "POST", body: { key } }));
export const useDisconnectTerranova = () => useWrite<void>(() => api("/hub_settings/terranova_link", { method: "DELETE" }));
