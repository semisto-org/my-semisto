import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Sur cet appareil » : l'abonnement Web Push de ce navigateur (v1
// `push_controller.js` + `POST /push_subscriptions`), plus le retrait et l'essai.
// À l'écran seulement : `/account/push` et `/account/push_subscriptions`.

export type EtatPush = { configured: boolean; vapid_public_key: string | null; devices: number; web_push_enabled: boolean; sent?: boolean };

const KEY = ["account", "push"];

export const useEtatPush = () =>
  useQuery<EtatPush>({ queryKey: KEY, queryFn: ({ signal }) => api<{ push: EtatPush }>("/account/push", { signal }).then((r) => r.push) });

function useEcriture<V>(fn: (v: V) => Promise<{ push: EtatPush }>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: fn, onSuccess: (r) => client.setQueryData(KEY, r.push) });
}

export const useDeposerAbonnement = () =>
  useEcriture((subscription: unknown) => api<{ push: EtatPush }>("/account/push_subscriptions", { method: "POST", body: { subscription } }));

export const useRetirerAbonnement = () =>
  useEcriture((endpoint: string) => api<{ push: EtatPush }>("/account/push_subscriptions", { method: "DELETE", body: { endpoint } }));

export const useEssaiPush = () => useEcriture((_: void) => api<{ push: EtatPush }>("/account/push_subscriptions/test", { method: "POST" }));
