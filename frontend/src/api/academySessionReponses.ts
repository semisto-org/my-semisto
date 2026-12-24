import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { EnteteDeSession } from "../pages/academy/EnteteSession";

// La sous-page « Réponses au formulaire » d'une session Academy
// (GET /my/academy/sessions/:id/answers, v1 `participant_lists/answers#show`) :
// la question libre du formulaire d'inscription et, pour chaque inscrit·e non
// annulé·e, sa réponse. Lecture pure ; l'export CSV reste la porte v1.

export type ReponseInscrit = {
  id: number;
  nom: string;
  fiche: string;
  date_label: string;
  reponse: string | null;
  question_posee: string | null;
  // « Comment as-tu connu cette formation ? »: labels ticked, [] = left blank, null = never asked.
  referral: string[] | null;
};

export type ReponsesSession = {
  id: number;
  entete: EnteteDeSession;
  question: string | null;
  referral_question: string;
  modifier_question: string | null;
  export_url: string;
  reponses: ReponseInscrit[];
};

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function useReponsesSession(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "reponses", id],
    queryFn: ({ signal }) =>
      api<{ academy_session_answers: ReponsesSession }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/answers`, { signal }).then(
        (r) => r.academy_session_answers,
      ),
    enabled: valide(id),
    retry: false,
  });
}
