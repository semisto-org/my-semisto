import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { SettingsFrame } from "./hubSettingsScreens";

// Les réglages simples et les intégrations du hub (C7) : la lecture de chaque
// écran (GET /my/hub/settings/{simple,nova,api_tokens}) et ses gestes. Les
// écritures passent par /hub_settings (mêmes méthodes que la v1), sauf la
// révocation d'un jeton. Admins du hub seulement. Les types suivent l'OpenAPI.

export type SimpleSettings = SettingsFrame & {
  language: { current: string; choices: { key: string; label: string }[] };
  finances: { safety_months: number | string; hourly_rate: string | null };
  taxes: { vat_rates: string; mileage_rate: string; mileage_ceiling: string | null; above_ceiling: boolean };
  google_calendar: { enabled: boolean; configured: boolean; missing: string[]; account: string };
  welcome_screen: { enabled: boolean; address: string | null; waiting: { id: number; name: string }[] };
};

export type Skill = {
  id: number;
  title: string;
  usage: string | null;
  kind: "savoir" | "minutes_template";
  meeting_type: { id: number; name: string } | null;
  enabled: boolean;
  pending: boolean;
  proposed_by: string | null;
  proposed_on: string;
  updated_on: string;
  body_html: string;
  // La source que l'éditeur reprend (pièces jointes décrites) ; null : le corps porte un élément qu'il ne garde pas.
  body_source_html: string | null;
};

export type Repo = { id: number; url: string; enabled: boolean; has_token: boolean };

export type NovaSettings = SettingsFrame & {
  proposals: Skill[];
  skills: Skill[];
  templates: Skill[];
  network_skills: { id: number; title: string; usage: string | null }[];
  repos: Repo[];
  network_repos: Repo[];
  meeting_types: { id: number; name: string }[];
  max_body: number;
};

// La consommation de Nova du hub (GET /my/hub/settings/nova_usage). Les coûts
// sont en euros, les tokens en entiers ; les recherches web se comptent à
// part, en requêtes. `label` vaut null quand le nom a disparu.
export type NovaUsageRow = {
  count: number;
  input: number;
  output: number;
  cache_creation: number;
  cache_read: number;
  total_tokens: number;
  web_search: number;
  cost_eur: number;
};
export type NovaUsageGroup = NovaUsageRow & { key: string | number; label: string | null };
export type NovaUsage = SettingsFrame & {
  start_date: string;
  end_date: string;
  eur_per_usd: number;
  total: NovaUsageRow;
  by_day: (NovaUsageRow & { date: string })[];
  peak_tokens: number;
  by_project: NovaUsageGroup[];
  by_ping: NovaUsageGroup[];
  by_model: NovaUsageGroup[];
  by_task: NovaUsageGroup[];
  by_user: NovaUsageGroup[];
};

export type ApiToken = {
  id: number;
  name: string;
  owner: string | null;
  scopes: string[];
  created_on: string;
  last_used: string;
  revoked: boolean;
  expired: boolean;
};

export type ApiTokensSettings = SettingsFrame & { tokens: ApiToken[]; issue_url: string };

const KEY = ["hub-settings"] as const;
// La clé des écrans C5 (Personnes, Groupes) : leur navigation se relit aussi.
const C5_KEY = ["hub-reglages"] as const;

function useRead<T>(screen: string, envelope: string, enabled: boolean) {
  return useQuery({
    queryKey: [...KEY, screen],
    queryFn: ({ signal }) => api<Record<string, T>>(`/my/hub/settings/${screen}`, { signal }).then((r) => r[envelope]!),
    enabled,
  });
}

// « Général » : les tuiles de la navigation, et l'état de celles qui en ont un
// (clé d'entrée → texte ; `attention` quand il attend un geste).
export type SettingsOverview = SettingsFrame & { states: Record<string, { text: string; attention: boolean }> };

export const useSettingsOverview = (enabled = true) => useRead<SettingsOverview>("overview", "hub_settings_overview", enabled);
export const useSimpleSettings = (enabled = true) => useRead<SimpleSettings>("simple", "hub_simple_settings", enabled);
export const useNovaSettings = (enabled = true) => useRead<NovaSettings>("nova", "hub_nova_settings", enabled);
// Une autre plage garde l'ancienne à l'écran le temps de charger : le
// formulaire de dates ne disparaît pas sous le doigt (et le focus avec lui).
export const useNovaUsage = (start: string | null, end: string | null, enabled = true) =>
  useQuery<NovaUsage>({
    queryKey: [...KEY, "nova_usage", start, end],
    queryFn: ({ signal }) => {
      const params = new URLSearchParams();
      if (start) params.set("start_date", start);
      if (end) params.set("end_date", end);
      const query = params.toString();
      return api<{ hub_nova_usage: NovaUsage }>(`/my/hub/settings/nova_usage${query ? `?${query}` : ""}`, { signal }).then((r) => r.hub_nova_usage);
    },
    placeholderData: keepPreviousData,
    enabled,
  });

// Adminland (v1 `/adminland`) : les chiffres du hub, ses administrateurs et, pour
// un·e superadmin, les portes vers le réseau des hubs et la prise d'identité.
export type Adminland = SettingsFrame & {
  members_count: number;
  projects_count: number;
  admins: { id: number; display_name: string }[];
  superadmin: boolean;
};
export const useAdminland = (enabled = true) => useRead<Adminland>("adminland", "hub_adminland", enabled);

export const useApiTokens = (enabled = true) => useRead<ApiTokensSettings>("api_tokens", "hub_api_tokens", enabled);

// Tout geste relit les écrans des réglages (la langue change aussi `me`).
function useWrite<V, R>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: () =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...KEY] }),
        client.invalidateQueries({ queryKey: [...C5_KEY] }),
        client.invalidateQueries({ queryKey: ["me"] }),
      ]),
  });
}

export const useUpdateLanguage = () => useWrite<string, unknown>((default_locale) => api("/hub_settings/locale", { method: "PATCH", body: { default_locale } }));

export const useUpdateFinances = () =>
  useWrite<{ safety_months: string; reference_hourly_rate_euros: string }, unknown>((v) => api("/hub_settings/finances", { method: "PATCH", body: v }));

export const useUpdateTaxes = () =>
  useWrite<{ vat_rates_text: string; mileage_rate_euros: string }, unknown>((v) => api("/hub_settings/fiscality", { method: "PATCH", body: v }));

export const useToggleGoogleCalendar = () => useWrite<boolean, unknown>((enabled) => api("/hub_settings/google_calendar", { method: "PATCH", body: { enabled } }));

export const useToggleWelcomeScreen = () => useWrite<boolean, unknown>((enabled) => api("/hub_settings/welcome_screen", { method: "PATCH", body: { enabled } }));

export type SkillInput = { title: string; usage: string; kind: Skill["kind"]; meeting_type_id: number | null; enabled?: boolean; body?: string };

export const useSaveSkill = () =>
  useWrite<{ id: number | null; fields: SkillInput }, { nova_skill: { id: number } }>(({ id, fields }) =>
    id ? api(`/hub_settings/nova_skills/${id}`, { method: "PATCH", body: { nova_skill: fields } }) : api("/hub_settings/nova_skills", { method: "POST", body: { nova_skill: fields } }),
  );

export const useToggleSkill = () => useWrite<number, unknown>((id) => api(`/hub_settings/nova_skills/${id}/toggle`, { method: "PATCH" }));
export const useApproveSkill = () => useWrite<number, unknown>((id) => api(`/hub_settings/nova_skills/${id}/approve`, { method: "PATCH" }));
export const useDeleteSkill = () => useWrite<number, unknown>((id) => api(`/hub_settings/nova_skills/${id}`, { method: "DELETE" }));

export const useAddRepo = () =>
  useWrite<{ repo_url: string; access_token: string }, unknown>((v) => api("/hub_settings/nova_skill_repos", { method: "POST", body: { nova_skill_repo: v } }));
export const useDeleteRepo = () => useWrite<number, unknown>((id) => api(`/hub_settings/nova_skill_repos/${id}`, { method: "DELETE" }));

export const useRevokeApiToken = () => useWrite<number, { token: ApiToken }>((id) => api(`/my/hub/settings/api_tokens/${id}`, { method: "DELETE" }));

// « Réassigner le travail de quelqu'un » : l'écran se relit à chaque choix
// (de qui, dans quel projet) pour dire combien avant d'agir ; appliquer est un
// geste de l'écran (un jeton Bearer reçoit 403 screen_only).
export type ReassignAction = "reassign" | "unassign" | "add";
export type Reassignment = SettingsFrame & {
  people: { id: number; name: string }[];
  projects: { id: number; name: string; pole: string | null }[];
  actions: { key: ReassignAction; label: string; hint: string }[];
  person_id: number | null;
  project_id: number | null;
  counts: { todos: number; cards: number; total: number; text: string } | null;
};

export function useReassignment(personId: number | null, projectId: number | null, enabled = true) {
  const params = new URLSearchParams();
  if (personId) params.set("person_id", String(personId));
  if (projectId) params.set("project_id", String(projectId));
  const query = params.toString();
  return useQuery({
    queryKey: [...KEY, "reassign", personId, projectId],
    queryFn: ({ signal }) =>
      api<{ hub_reassignment: Reassignment }>(`/my/hub/settings/reassign${query ? `?${query}` : ""}`, { signal }).then((r) => r.hub_reassignment),
    placeholderData: (previous) => previous,
    enabled,
  });
}

export const useApplyReassignment = () =>
  useWrite<
    { person_id: number; project_id: number | null; mass_action: ReassignAction; target_id: number | null },
    { hub_reassignment: Reassignment & { touched: number; message: string } }
  >((body) => api("/my/hub/settings/reassign", { method: "POST", body }));
