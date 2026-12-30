import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { SettingsFrame } from "./hubSettingsScreens";

// Réglages du hub › Données (C9) : les exports, la corbeille et le journal des
// e-mails (GET /my/hub/settings/…). Admins du hub seulement. Restaurer passe
// par les gestes déjà dans l'API. Les types suivent les entrées OpenAPI.

export type ExportStatus = "pending" | "running" | "ready" | "failed";

export type HubExport = {
  id: number;
  status: ExportStatus;
  label: string;
  created_at: string;
  requested_by: string | null;
  recordings: number | null;
  files: number | null;
  expires_at: string | null;
  expired: boolean;
  downloadable: boolean;
};

export type HubExports = SettingsFrame & { exports: HubExport[]; running: boolean; retention_days: number };

export type TrashedProject = { id: number; name: string; trashed_at: string | null; kept: boolean };
export type TrashedItem = {
  id: number;
  title: string;
  type: string;
  project: { id: number; name: string } | null;
  trashed_at: string | null;
  kept: string | null;
};
export type HubTrash = SettingsFrame & { projects: TrashedProject[]; items: TrashedItem[]; truncated: boolean; limit: number };

export type EmailStatus = "sent" | "failed" | "skipped";
export type EmailRow = {
  id: number;
  sent_at: string;
  recipient: string;
  kind: string;
  sign_in: boolean;
  status: EmailStatus;
  status_label: string;
  reason: string | null;
  error: string | null;
};
export type HubEmails = SettingsFrame & {
  filters: { q: string; status: EmailStatus | null; sign_in: boolean };
  statuses: { key: EmailStatus; label: string }[];
  retention_days: number;
  page: number;
  more: boolean;
  emails: EmailRow[];
};

const KEY = ["hub-reglages"] as const;

export function useHubExports(enabled = true) {
  return useQuery<HubExports>({
    queryKey: [...KEY, "exports"],
    queryFn: ({ signal }) => api<{ hub_settings_exports: HubExports }>("/my/hub/settings/exports", { signal }).then((r) => r.hub_settings_exports),
    enabled,
    // Un export en vol se suit tout seul, toutes les 5 secondes.
    refetchInterval: (q) => (q.state.data?.running ? 5000 : false),
  });
}

export function useStartExport() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ export: HubExport }>("/my/hub/settings/exports", { method: "POST" }),
    onSettled: () => client.invalidateQueries({ queryKey: [...KEY, "exports"] }),
  });
}

// Un lien signé de 5 minutes, à cette personne et pour cet export.
export function useExportDownloadLink() {
  return useMutation({
    mutationFn: (id: number) => api<{ url: string; expires_in: number }>(`/my/hub/settings/exports/${id}/download_link`, { method: "POST" }),
  });
}

export function useHubTrash(enabled = true) {
  return useQuery<HubTrash>({
    queryKey: [...KEY, "trash"],
    queryFn: ({ signal }) => api<{ hub_settings_trash: HubTrash }>("/my/hub/settings/trash", { signal }).then((r) => r.hub_settings_trash),
    enabled,
  });
}

export function useRestoreFromTrash() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ kind, id }: { kind: "project" | "item"; id: number }) =>
      kind === "project" ? api(`/hub_settings/trash/projects/${id}/restore`, { method: "POST" }) : api(`/recordings/${id}/restore`, { method: "POST" }),
    onSuccess: () => client.invalidateQueries({ queryKey: [...KEY, "trash"] }),
  });
}

export function useHubEmails(params: URLSearchParams, enabled = true) {
  const query = params.toString();
  return useQuery<HubEmails>({
    queryKey: [...KEY, "emails", query],
    queryFn: ({ signal }) =>
      api<{ hub_settings_emails: HubEmails }>(`/my/hub/settings/emails${query ? `?${query}` : ""}`, { signal }).then((r) => r.hub_settings_emails),
    placeholderData: keepPreviousData,
    enabled,
  });
}
