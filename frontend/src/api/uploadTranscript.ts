import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";

// La transcription serveur d'un fichier audio ou vidéo (v1 `uploads/transcripts`,
// ISC-1293 à 1300) : GET /api/v1/uploads/:id/transcript lit l'état (404
// transcript_not_found tant que le fichier n'a jamais été transcrit),
// POST lance (ou « Retranscrire », une nouvelle transcription), POST /retry
// relance la dernière après un échec. `:id` est l'identifiant du recording du
// fichier, avec le hub du projet en X-Hub-Id.

export type EtatTranscription = "pending" | "processing" | "ready" | "failed" | "unavailable";

export type Transcription = {
  id: number;
  status: EtatTranscription;
  error_code: string | null;
  failure_message: string | null;
  processing_elapsed_seconds: number | null;
  duration_seconds: number | null;
  slices_done: number;
  slices_total: number;
  document_recording_id: number | null;
};

export type TranscriptionDuFichier = {
  transcript: Transcription;
  documents: { id: number; document_recording_id: number; created_at: string }[];
};

export const transcriptionKey = (uploadId: number) => ["upload-transcript", uploadId] as const;

// Tant que le serveur travaille, la page se met à jour toute seule (comme la
// diffusion de la v1) : on relit toutes les quatre secondes.
export function useTranscriptionDuFichier(uploadId: number, hubId: number) {
  return useQuery<TranscriptionDuFichier | null>({
    queryKey: transcriptionKey(uploadId),
    queryFn: async ({ signal }) => {
      try {
        return await api<TranscriptionDuFichier>(`/uploads/${uploadId}/transcript`, { signal, hubId });
      } catch (e) {
        if (e instanceof ApiError && e.status === 404 && e.code === "transcript_not_found") return null;
        throw e;
      }
    },
    refetchInterval: (q) => {
      const s = q.state.data?.transcript.status;
      return s === "pending" || s === "processing" ? 4000 : false;
    },
  });
}

export function useLancerTranscription(uploadId: number, hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (a: { relancer: boolean }) =>
      api(`/uploads/${uploadId}/transcript${a.relancer ? "/retry" : ""}`, { method: "POST", hubId }),
    onSettled: () => client.invalidateQueries({ queryKey: transcriptionKey(uploadId) }),
  });
}
