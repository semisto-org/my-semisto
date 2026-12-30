import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { MailboxColor } from "../mail/colors";
import { api } from "./client";
import type { SettingsFrame } from "./hubSettingsScreens";

// The shared mailboxes of the Mail space, for the hub settings (admins only).

export type Mailbox = {
  id: number;
  email_address: string;
  name: string;
  color: MailboxColor;
  status: "pending" | "active" | "access_lost" | "disconnected";
  connected_by: string | null;
  synced_at: string | null;
  import: { finished: boolean; count: number; total: number | null };
};

export type HubMailboxes = SettingsFrame & {
  available: boolean;
  colors: MailboxColor[];
  mailboxes: Mailbox[];
  people: { id: number; name: string }[];
};

const KEY = ["hub-settings", "mailboxes"] as const;

const importing = (m: Mailbox) => m.status === "active" && !m.import.finished;

// While a history is being copied, the screen follows it.
export const useHubMailboxes = (enabled: boolean) =>
  useQuery({
    queryKey: KEY,
    queryFn: ({ signal }) => api<{ hub_mailboxes: HubMailboxes }>("/my/hub/settings/mailboxes", { signal }).then((r) => r.hub_mailboxes),
    enabled,
    refetchInterval: (query) => (query.state.data?.mailboxes.some(importing) ? 5000 : false),
  });

function useWrite<V, R>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: call, onSuccess: () => client.invalidateQueries({ queryKey: ["hub-settings"] }) });
}

// The address of Google's sign-in: the page then goes there.
export const useConnectMailbox = () =>
  useMutation({
    mutationFn: (mailboxId: number | null) =>
      api<{ url: string }>("/hub_settings/mailboxes/authorization", { method: "POST", body: mailboxId ? { mailbox_id: mailboxId } : {} }).then((r) => r.url),
  });

export type MailboxLook = { id: number; name: string; color: MailboxColor };
export const useConfirmMailbox = () =>
  useWrite<MailboxLook, { mailbox: Mailbox }>(({ id, ...body }) => api(`/hub_settings/mailboxes/${id}/confirm`, { method: "POST", body }));
export const useUpdateMailbox = () => useWrite<MailboxLook, { mailbox: Mailbox }>(({ id, ...body }) => api(`/hub_settings/mailboxes/${id}`, { method: "PATCH", body }));
export const useDisconnectMailbox = () => useWrite<number, { mailbox: Mailbox }>((id) => api(`/hub_settings/mailboxes/${id}/disconnect`, { method: "POST" }));
export const useDeleteMailbox = () => useWrite<number, void>((id) => api(`/hub_settings/mailboxes/${id}`, { method: "DELETE" }));
