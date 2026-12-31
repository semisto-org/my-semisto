import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { SessionHeaderBar } from "../pages/academy/SessionHeader";

// La sous-page « Retours de séance » d'une session Academy
// (GET /my/academy/sessions/:id/feedbacks, v1 `participant_lists/session_feedbacks#index`) :
// les séances datées dans l'ordre chronologique, sous chacune ses retours du plus
// récent au plus ancien. « Noter une séance » : POST sur la même adresse.

export type ClassSessionBack = {
  id: number;
  rating: number;
  rating_label: string;
  recommend: boolean | null;
  recommend_label: string | null;
  comment: string | null;
  date_label: string;
};

export type FeedbackClassSession = { id: number; label: string; count_label: string; feedbacks: ClassSessionBack[] };

export type SessionFeedback = {
  id: number;
  header: SessionHeaderBar;
  can_write: boolean;
  notes: { value: number; label: string }[];
  class_sessions: FeedbackClassSession[];
};

export type NewBack = { class_session_id: number; rating: number; comment: string; would_recommend: boolean | null };

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);
const key = (id: string | number | undefined) => ["academy", "retours", String(id ?? "")];

export function useSessionFeedback(id: string | undefined) {
  return useQuery({
    queryKey: key(id),
    queryFn: ({ signal }) =>
      api<{ academy_session_feedbacks: SessionFeedback }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/feedbacks`, { signal }).then(
        (r) => r.academy_session_feedbacks,
      ),
    enabled: valid(id),
    retry: false,
  });
}

export function useNoteClassSession(sessionId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (r: NewBack) => api<{ return_to: { id: number } }>(`/my/academy/sessions/${sessionId}/feedbacks`, { method: "POST", body: r }),
    // Rendre la promesse garde le geste « en cours » jusqu'à la relecture.
    onSettled: () => client.invalidateQueries({ queryKey: key(sessionId) }),
  });
}
