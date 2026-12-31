import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { Person } from "./academySettings";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// Une séance d'une session Academy, à ajouter ou à modifier
// (GET /my/academy/sessions/:id/classes/new et …/seances/:seanceId), d'après le
// composer v1 sur un projet Academy. Garde de l'onglet « Aperçu ». Les écritures
// passent par les portes existantes : POST /recordings/:calendrier/schedule_entries,
// PATCH et DELETE /recordings/:id/schedule_entry, POST et DELETE /recordings/:id/cancel.

export type ClassSessionFields = {
  title: string;
  start_date: string | null;
  start_time: string | null;
  end_date: string | null;
  end_time: string | null;
  all_day: boolean;
  meeting_point: string;
  // Le déroulé de la journée, heure par heure (texte riche).
  unrolled: string;
  unrolled_editable?: boolean;
  accommodation: string;
  // Le serveur dit si l'éditeur sait relire le texte (vidéo, cadre intégré, pièces jointes gardés) ; absent, l'écran en juge.
  accommodation_editable?: boolean;
  meal: string;
  meal_editable?: boolean;
  to_take: string;
  facilitators: number[];
};

export type ClassSessionPage = {
  id: number | null;
  session_id: number;
  project_id: number;
  reading: boolean;
  calendar_id: number;
  header: ApiSessionHeader;
  return_to: string;
  links: { more_options: string; record_sheet: string | null };
  fields: ClassSessionFields;
  series: boolean;
  rule: boolean;
  cancellation: { canceled: boolean; reason: string | null; possible: boolean; restore: boolean } | null;
  offerable_facilitators: Person[];
};

export type Reach = "this" | "following" | "all";

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function useClassSession(sessionId: string | undefined, classSessionId: string | undefined) {
  const fresh = classSessionId === undefined;
  return useQuery({
    queryKey: ["academy", "seance", sessionId, classSessionId ?? "new"],
    queryFn: ({ signal }) =>
      api<{ academy_class_session: ClassSessionPage }>(
        `/my/academy/sessions/${encodeURIComponent(sessionId ?? "")}/classes/${fresh ? "new" : encodeURIComponent(classSessionId)}`,
        { signal },
      ).then((r) => r.academy_class_session),
    enabled: valid(sessionId) && (fresh || valid(classSessionId)),
    retry: false,
  });
}

export type ClassSessionAction =
  | { gesture: "ajouter"; calendar: number; fields: Record<string, unknown> }
  | { gesture: "modifier"; id: number; fields: Record<string, unknown>; scope?: Reach }
  | { gesture: "annuler"; id: number; reason: string }
  | { gesture: "retablir"; id: number }
  | { gesture: "supprimer"; id: number; scope?: Reach };

function call(g: ClassSessionAction) {
  switch (g.gesture) {
    case "ajouter":
      return api(`/recordings/${g.calendar}/schedule_entries`, { method: "POST", body: { schedule_entry: g.fields } });
    case "modifier":
      return api(`/recordings/${g.id}/schedule_entry`, {
        method: "PATCH",
        body: { schedule_entry: g.fields, ...(g.scope ? { recurring_scope: g.scope } : {}) },
      });
    case "annuler":
      return api(`/recordings/${g.id}/cancel`, { method: "POST", body: { reason: g.reason } });
    case "retablir":
      return api(`/recordings/${g.id}/cancel`, { method: "DELETE" });
    case "supprimer":
      return api(`/recordings/${g.id}/schedule_entry${g.scope ? `?recurring_scope=${g.scope}` : ""}`, { method: "DELETE" });
  }
}

// La séance et l'Aperçu se relisent après chaque geste. Une séance supprimée
// ne se relit pas (elle sortirait en 404 sous les yeux de la personne).
export function useClassSessionAction() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: ClassSessionAction) => call(g) as Promise<unknown>,
    onSettled: (_d, _e, g) =>
      client.invalidateQueries({ queryKey: ["academy"], refetchType: g.gesture === "supprimer" ? "none" : "active" }),
  });
}
