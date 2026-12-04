import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Mes boosts » (v2), d'après la v1 /boosts : les boosts que d'autres m'ont
// donnés dans le hub courant, une journée puis une carte par élément boosté,
// et le réglage « toutes les 3 heures ». GET /my/boosts, PATCH /my/boosts/notifications.

export type BoostRecu = { id: number; content: string; booster: { id: number; name: string | null }; created_at: string };
export type CarteBoost = {
  key: string;
  type_label: string;
  title: string;
  excerpt: string | null;
  lien: { app: string } | { v1: string } | null;
  boosts: BoostRecu[];
};
export type JourBoosts = { date: string; label: string; cards: CarteBoost[] };
export type MesBoosts = { notify: boolean; days: JourBoosts[] };

const KEY = ["my", "boosts"] as const;

export const useMesBoosts = () =>
  useQuery({ queryKey: KEY, queryFn: ({ signal }) => api<{ my_boosts: MesBoosts }>("/my/boosts", { signal }).then((r) => r.my_boosts) });

export function useAvisBoosts() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (enabled: boolean) =>
      api<{ my_boosts_notifications: { enabled: boolean } }>("/my/boosts/notifications", { method: "PATCH", body: { enabled } }).then(
        (r) => r.my_boosts_notifications.enabled,
      ),
    onSuccess: (enabled) => client.setQueryData<MesBoosts>(KEY, (old) => (old ? { ...old, notify: enabled } : old)),
  });
}
