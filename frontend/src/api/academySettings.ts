import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// L'onglet « Réglages » d'une session Academy (GET /my/academy/sessions/:id/settings,
// v1 `trainings#edit`). Garde de l'écran v1 : membre du projet, sans grant
// `academio`. Les écritures passent par les portes existantes :
// PATCH /projects/:id (nom, dates), PATCH /projects/:id/training (le reste),
// POST /projects/:id/training/apply_template et PATCH /projects/:id/training/trash.

export type SettingsFields = {
  nom: string;
  du: string | null;
  au: string | null;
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

export type Choice = { cle: string; libelle: string };
export type Person = { id: number; nom: string };

export type SettingsPage = {
  id: number;
  projet_id: number;
  entete: ApiSessionHeader;
  fields: SettingsFields;
  types: Person[];
  lieux: Person[];
  statuses: Choice[];
  modes: Choice[];
  offerable_facilitators: Person[];
  offerable_access: Person[];
  gabarit: boolean;
  checklist_progress: { faits: number; total: number };
  prix: { base_cents: number | null; deposit_cents: number | null; tva: number | null; other_rates: number; packs: number; modifier: string };
  class_sessions_url: string;
  suppression: { admin: boolean; inscrits: number; possible: boolean; jours: number };
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);
const key = (id: string | undefined) => ["academy", "reglages", id] as const;

export function useSettings(id: string | undefined) {
  return useQuery({
    queryKey: key(id),
    queryFn: ({ signal }) =>
      api<{ academy_session_reglages: SettingsPage }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/settings`, { signal }).then(
        (r) => r.academy_session_reglages,
      ),
    enabled: valid(id),
    retry: false,
  });
}

export type SettingsAction =
  | { geste: "session"; fields: { name?: string; starts_on?: string; ends_on?: string } }
  | { geste: "formation"; fields: Record<string, unknown> }
  | { geste: "gabarit" }
  | { geste: "supprimer" };

function call(projectId: number, g: SettingsAction) {
  switch (g.geste) {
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
      g.geste === "supprimer"
        ? client.invalidateQueries({ queryKey: ["academy"], refetchType: "none" })
        : client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
