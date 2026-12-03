import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { EnteteDeSession } from "../pages/academy/EnteteSession";

// La sous-page « Retours de séance » d'une session Academy
// (GET /my/academy/sessions/:id/feedbacks, v1 `participant_lists/session_feedbacks#index`) :
// les séances datées dans l'ordre chronologique, sous chacune ses retours du plus
// récent au plus ancien. « Noter une séance » : POST sur la même adresse.

export type RetourSeance = {
  id: number;
  rating: number;
  rating_label: string;
  recommend: boolean | null;
  recommend_label: string | null;
  comment: string | null;
  date_label: string;
};

export type SeanceRetours = { id: number; label: string; count_label: string; retours: RetourSeance[] };

export type RetoursSession = {
  id: number;
  entete: EnteteDeSession;
  can_write: boolean;
  notes: { value: number; label: string }[];
  seances: SeanceRetours[];
};

export type NouveauRetour = { seance_id: number; rating: number; comment: string; would_recommend: boolean | null };

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);
const cle = (id: string | number | undefined) => ["academy", "retours", String(id ?? "")];

export function useRetoursSession(id: string | undefined) {
  return useQuery({
    queryKey: cle(id),
    queryFn: ({ signal }) =>
      api<{ academy_session_feedbacks: RetoursSession }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/feedbacks`, { signal }).then(
        (r) => r.academy_session_feedbacks,
      ),
    enabled: valide(id),
    retry: false,
  });
}

export function useNoterSeance(sessionId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (r: NouveauRetour) => api<{ retour: { id: number } }>(`/my/academy/sessions/${sessionId}/feedbacks`, { method: "POST", body: r }),
    // Rendre la promesse garde le geste « en cours » jusqu'à la relecture.
    onSettled: () => client.invalidateQueries({ queryKey: cle(sessionId) }),
  });
}
