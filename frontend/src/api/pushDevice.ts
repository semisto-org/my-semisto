import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Sur cet appareil » : l'abonnement Web Push de ce navigateur (v1
// `push_controller.js` + `POST /push_subscriptions`), plus le retrait et l'essai.
// À l'écran seulement : `/account/push` et `/account/push_subscriptions`.

export type PushState = { configured: boolean; vapid_public_key: string | null; devices: number; web_push_enabled: boolean; sent?: boolean };

const KEY = ["account", "push"];

export const usePushState = () =>
  useQuery<PushState>({ queryKey: KEY, queryFn: ({ signal }) => api<{ push: PushState }>("/account/push", { signal }).then((r) => r.push) });

function useWriting<V>(fn: (v: V) => Promise<{ push: PushState }>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: fn, onSuccess: (r) => client.setQueryData(KEY, r.push) });
}

export const useDropSubscription = () =>
  useWriting((subscription: unknown) => api<{ push: PushState }>("/account/push_subscriptions", { method: "POST", body: { subscription } }));

export const useRemoveSubscription = () =>
  useWriting((endpoint: string) => api<{ push: PushState }>("/account/push_subscriptions", { method: "DELETE", body: { endpoint } }));

export const usePushAttempt = () => useWriting((_: void) => api<{ push: PushState }>("/account/push_subscriptions/test", { method: "POST" }));
