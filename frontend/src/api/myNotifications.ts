import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";

// « Pour toi », tous hubs fusionnés (app/models/notifications_personnelles.rb).

export type LigneNotif = {
  ids: number[];
  kind: string;
  phrase: string;
  complement: string | null;
  acteurs: string[];
  acteurs_total: number;
  title: string | null;
  recording_id: number | null;
  project: string | null;
  hub_id: number | null;
  created_at: string;
  count: number;
};

export type PourToi = { hubs: { id: number; name: string }[]; a_toi: LigneNotif[]; du_nouveau: LigneNotif[] };

const base = ["my-notifications"] as const;

export function usePourToi() {
  return useQuery<PourToi>({
    queryKey: base,
    queryFn: ({ signal }) => api<{ my_notifications: PourToi }>("/my/notifications", { signal }).then((r) => r.my_notifications),
  });
}

// Marquer lu : des lignes précises (`ids`), ou tout « Du nouveau » (sans ids).
// `keepalive` quand on quitte la page en même temps (ouvrir une ligne).
export function marquerLu(ids?: number[], keepalive = false) {
  return api<{ marked_read: number }>("/my/notifications/read", { method: "POST", body: ids ? { ids } : {}, keepalive });
}

export function useMarquerLu() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (ids: number[] | undefined) => marquerLu(ids),
    onSettled: () =>
      Promise.all([client.invalidateQueries({ queryKey: base }), client.invalidateQueries({ queryKey: homeQueryKey })]),
  });
}
