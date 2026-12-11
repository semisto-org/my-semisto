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
    weekly_tasks_email_enabled: boolean;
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

// #747 : la part facturée de mes heures, de janvier à aujourd'hui (lecture seule).
// `share` est null sans aucune heure ; `value_cents` est null sans aucun taux.
export type TimesheetRatio = {
  from: string;
  to: string;
  share: number | null;
  total_hours: number;
  within_package_hours: number;
  beyond_package_hours: number;
  volunteer_hours: number;
  billable_hours: number;
  value_cents: number | null;
  valued_hours: number | null;
};

type AccountPage = { account: Account; choices: AccountChoices; timesheet_ratio: TimesheetRatio | null };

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

// ── Les portes d'accès au compte (AccountSecurityController) ─────────────────
// À l'écran seulement, jamais sous impersonation : le serveur refuse le reste.

type Emails = { email: string; secondary_emails: Account["secondary_emails"] };

// Les adresses : la réponse remplace celles que la page montre.
function useEmailsWrite<V>(call: (v: V) => Promise<Emails>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: (r) => {
      client.setQueryData<AccountPage>(KEY, (old) => (old ? { ...old, account: { ...old.account, email: r.email, secondary_emails: r.secondary_emails } } : old));
      void client.invalidateQueries({ queryKey: ["me"] });
    },
  });
}

// Changer l'adresse principale demande le mot de passe actuel (c'est là que part le lien de réinitialisation).
export const useSaveEmail = () =>
  useEmailsWrite((v: { email_address: string; current_password: string }) => api<Emails>("/account/email", { method: "PATCH", body: v }));
export const useAddEmail = () => useEmailsWrite((email: string) => api<Emails>("/account/emails", { method: "POST", body: { email } }));
export const useRemoveEmail = () => useEmailsWrite((id: number) => api<Emails>(`/account/emails/${id}`, { method: "DELETE" }));
export const useResendEmail = () => useEmailsWrite((id: number) => api<Emails>(`/account/emails/${id}/resend`, { method: "POST" }));
export const useMakePrimaryEmail = () => useEmailsWrite((id: number) => api<Emails>(`/account/emails/${id}/primary`, { method: "POST" }));

export const useChangePassword = () =>
  useMutation({
    mutationFn: (v: { current_password: string; password: string; password_confirmation: string }) =>
      api("/account/password", { method: "PATCH", body: v }),
  });

// L'avatar : le fichier part d'abord en envoi direct, puis son `signed_id`.
export function useUploadAvatar() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (avatar: string) => api("/account/avatar", { method: "POST", body: { avatar } }),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: KEY });
      void client.invalidateQueries({ queryKey: ["me"] });
    },
  });
}

export type ApiTokenRow = { id: number; name: string; scopes: string[]; revoked: boolean; last_used: string };
export type ApiTokens = { tokens: ApiTokenRow[]; grantable_scopes: string[]; out_of_reach: string[] };
const TOKENS = ["account", "api_tokens"] as const;

export const useApiTokens = () => useQuery({ queryKey: TOKENS, queryFn: ({ signal }) => api<ApiTokens>("/account/api_tokens", { signal }) });

// La création rend le secret, une seule fois (`raw_token`) : il ne va pas dans le cache.
export function useCreateApiToken() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { name: string; scopes: string[] }) =>
      api<ApiTokens & { created: ApiTokenRow; raw_token: string }>("/account/api_tokens", { method: "POST", body: v }),
    onSuccess: ({ tokens, grantable_scopes, out_of_reach }) => client.setQueryData<ApiTokens>(TOKENS, { tokens, grantable_scopes, out_of_reach }),
  });
}

export function useRevokeApiToken() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<ApiTokens>(`/account/api_tokens/${id}`, { method: "DELETE" }),
    onSuccess: (r) => client.setQueryData<ApiTokens>(TOKENS, r),
  });
}

// L'e-mail du lundi (« Mes tâches »), réglé seul : la réponse est le compte.
export const useSaveWeeklyTasksEmail = () =>
  useAccountWrite((enabled: boolean) => api("/account/weekly_tasks_email", { method: "PATCH", body: { enabled } }));
