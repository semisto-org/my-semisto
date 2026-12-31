import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// L'onglet « Réglages » d'une session Academy (GET /my/academy/sessions/:id/settings,
// v1 `trainings#edit`). Garde de l'écran v1 : membre du projet, sans grant
// `academio`. Les écritures passent par les portes existantes :
// PATCH /projects/:id (nom, dates), PATCH /projects/:id/training (le reste),
// POST /projects/:id/training/apply_template et PATCH /projects/:id/training/trash.

export type SettingsFields = {
  name: string;
  from: string | null;
  until: string | null;
  training_type_id: number | null;
  training_location_id: number | null;
  academy_status: string;
  registration_mode: string;
  max_participants: number;
  requires_accommodation: boolean;
  share_participant_directory: boolean;
  documents_sent: boolean;
  expenses_received: boolean;
  facilitator_ids: number[];
  access_contact_ids: number[];
  checklist: string;
  coordinator_note: string;
  photo_album_url: string;
  activity_feedback: string;
};

export type Choice = { key: string; label: string };
export type Person = { id: number; name: string };

export type SettingsPage = {
  id: number;
  project_id: number;
  header: ApiSessionHeader;
  fields: SettingsFields;
  types: Person[];
  locations: Person[];
  statuses: Choice[];
  modes: Choice[];
  offerable_facilitators: Person[];
  offerable_access: Person[];
  template: boolean;
  checklist_progress: { done: number; total: number };
  price: { base_cents: number | null; deposit_cents: number | null; vat: number | null; other_rates: number; packs: number; edit: string };
  class_sessions_url: string;
  deletion: { admin: boolean; registrants: number; possible: boolean; days: number };
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);
const key = (id: string | undefined) => ["academy", "reglages", id] as const;

export function useSettings(id: string | undefined) {
  return useQuery({
    queryKey: key(id),
    queryFn: ({ signal }) =>
      api<{ academy_session_settings: SettingsPage }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/settings`, { signal }).then(
        (r) => r.academy_session_settings,
      ),
    enabled: valid(id),
    retry: false,
  });
}

export type SettingsAction =
  | { gesture: "session"; fields: { name?: string; starts_on?: string; ends_on?: string } }
  | { gesture: "formation"; fields: Record<string, unknown> }
  | { gesture: "gabarit" }
  | { gesture: "supprimer" };

function call(projectId: number, g: SettingsAction) {
  switch (g.gesture) {
    case "session":
      return api(`/projects/${projectId}`, { method: "PATCH", body: g.fields });
    case "formation":
      return api(`/projects/${projectId}/training`, { method: "PATCH", body: g.fields });
    case "gabarit":
      return api<{ applied: boolean }>(`/projects/${projectId}/training/apply_template`, { method: "POST" });
    case "supprimer":
      return api(`/projects/${projectId}/training/trash`, { method: "PATCH" });
  }
}

// La relecture fait partie du geste : l'annonce et les champs portent sur
// l'état relu. Le nom et les dates s'affichent sur tous les onglets de la
// session : tout l'Academy se relit. Une session supprimée ne se relit pas.
export function useSettingsAction(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: SettingsAction) => call(projectId, g) as Promise<unknown>,
    onSettled: (_d, _e, g) =>
      g.gesture === "supprimer"
        ? client.invalidateQueries({ queryKey: ["academy"], refetchType: "none" })
        : client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
