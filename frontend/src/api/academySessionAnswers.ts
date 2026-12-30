import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { SessionHeaderBar } from "../pages/academy/SessionHeader";

// La sous-page « Réponses au formulaire » d'une session Academy
// (GET /my/academy/sessions/:id/answers, v1 `participant_lists/answers#show`) :
// la question libre du formulaire d'inscription et, pour chaque inscrit·e non
// annulé·e, sa réponse. Lecture pure ; l'export CSV reste la porte v1.

export type RegisteredAnswer = {
  id: number;
  nom: string;
  fiche: string;
  date_label: string;
  reponse: string | null;
  question_posee: string | null;
  // « Comment as-tu connu cette formation ? »: labels ticked, [] = left blank, null = never asked.
  referral: string[] | null;
};

export type SessionAnswers = {
  id: number;
  entete: SessionHeaderBar;
  question: string | null;
  referral_question: string;
  modifier_question: string | null;
  export_url: string;
  reponses: RegisteredAnswer[];
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function useSessionAnswers(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "reponses", id],
    queryFn: ({ signal }) =>
      api<{ academy_session_answers: SessionAnswers }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/answers`, { signal }).then(
        (r) => r.academy_session_answers,
      ),
    enabled: valid(id),
    retry: false,
  });
}
