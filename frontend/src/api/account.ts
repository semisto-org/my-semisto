import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Mon compte » (v2) : la lecture (GET /account, avec les choix de l'écran
// et leurs libellés) et les gestes de l'API existante (/account/…), toujours
// sur le compte de la personne connectée. Les types suivent l'OpenAPI.

type Choice<K = string> = { key: K; label: string };

export type Account = {
  id: number;
  name: string;
  first_name: string | null;
  last_name: string | null;
  email: string;
  timezone: string | null;
  locale: string;
  birthday: { day: number; month: number } | null;
  secondary_emails: { id: number; email: string; confirmed: boolean }[];
  time_format: string;
  avatar: boolean;
  avatar_url: string | null;
  away: { from: string | null; until: string | null; message: string | null; text: string | null };
  notifications_silenced: boolean;
  notifications: {
    boost_notifications: boolean;
    web_push_enabled: boolean;
    notification_scope: string;
    event_reminders: boolean;
    deadline_reminders: boolean;
    daily_digest_enabled: boolean;
    quiet_hours_enabled: boolean;
    quiet_hours_start: string | null;
    quiet_hours_end: string | null;
    quiet_hours_days: number[];
    muted_kinds: string[];
    mutable_kinds: string[];
  };
};

export type AccountChoices = {
  locales: Choice[];
  time_formats: (Choice & { preview: string })[];
  timezones: Choice[];
  months: Choice<number>[];
  notification_scopes: Choice[];
  notification_kinds: Choice[];
  days: Choice<number>[];
};

type AccountPage = { account: Account; choices: AccountChoices };

const KEY = ["account"] as const;

export const useAccount = () =>
  useQuery({ queryKey: KEY, queryFn: ({ signal }) => api<AccountPage>("/account", { signal }) });

// Every gesture answers with the account: it replaces what the page shows.
// The language and the name are also in `me`, which is read again.
export function useAccountWrite<V>(call: (v: V) => Promise<{ account: Account }>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: (r) => {
      client.setQueryData<AccountPage>(KEY, (old) => (old ? { ...old, account: r.account } : old));
      void client.invalidateQueries({ queryKey: ["me"] });
    },
  });
}

export type ProfileInput = {
  first_name: string;
  last_name: string;
  timezone: string | null;
  birthday_day: number | null;
  birthday_month: number | null;
};

export const useSaveProfile = () => useAccountWrite((v: ProfileInput) => api("/account", { method: "PATCH", body: v }));
export const useRemoveAvatar = () => useAccountWrite(() => api("/account/avatar", { method: "DELETE" }));
export const useSaveLanguage = () => useAccountWrite((locale: string) => api("/account/language", { method: "PATCH", body: { locale } }));
export const useSaveTimeFormat = () => useAccountWrite((time_format: string) => api("/account/preferences", { method: "PATCH", body: { time_format } }));
export const useSaveAway = () =>
  useAccountWrite((v: { away_from: string; away_until: string; away_message: string }) => api("/account/away", { method: "PATCH", body: v }));
export const useClearAway = () => useAccountWrite(() => api("/account/away", { method: "DELETE" }));

export type NotificationsInput = {
  notification_scope: string;
  notify_kinds: string[];
  boost_notifications: boolean;
  event_reminders: boolean;
  deadline_reminders: boolean;
  web_push_enabled: boolean;
  daily_digest_enabled: boolean;
  quiet_hours_enabled: boolean;
  quiet_hours_start: string | null;
  quiet_hours_end: string | null;
  quiet_hours_days: number[];
};

export const useSaveNotifications = () =>
  useAccountWrite((v: NotificationsInput) => api("/account/notifications", { method: "PATCH", body: v }));

// The « Shhh » switch answers {silenced}: the page writes it back itself.
export function useSilence() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (on: boolean) => api<{ silenced: boolean }>("/notifications/silence", { method: on ? "POST" : "DELETE" }),
    onSuccess: (r) =>
      client.setQueryData<AccountPage>(KEY, (old) => (old ? { ...old, account: { ...old.account, notifications_silenced: r.silenced } } : old)),
  });
}
