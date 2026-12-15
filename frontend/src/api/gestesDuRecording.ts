import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les gestes ••• communs à tout élément d'un projet (message, document, tâche,
// liste, carte, lien cloud, fichier), écrits une fois sur la spine :
// GET /api/v1/recordings/:id/gestures dit ce qui est offert à la personne, et
// les gestes passent par /recordings/:id/{move,copy,spotlight,public_link}.

export type LienPublic = { recording_id: number; active: boolean; include_comments: boolean; token: string; url: string };

export type EvenementDeLElement = { id: number; action: string; actor: string | null; created_at: string };

export type GestesDuRecording = {
  recording_id: number;
  writable: boolean;
  movable: boolean;
  copyable: boolean;
  // « Ranger dans la Bibliothèque » (dossier, document, fichier ou lien du coffre d'un projet).
  library_movable?: boolean;
  spotlightable: boolean;
  spotlighted: boolean;
  // Retirer la mise en avant reste possible sur un élément archivé.
  unspotlightable: boolean;
  shareable: boolean;
  minutes_only: boolean;
  // Mon signet sur l'élément (le « Signet » de la barre de la v1), offert aussi en lecture seule.
  bookmarked?: boolean;
  public_link: LienPublic | null;
  destinations: { id: number; name: string; hq: boolean }[];
  events: EvenementDeLElement[];
  // « Prévenus » : les noms de ceux qui ont reçu une notification ; null sans droit d'écriture.
  notified: string[] | null;
};

export const gestesKey = (recordingId: number) => ["recording-gestures", recordingId] as const;

export function useGestesDuRecording(recordingId: number, hubId: number) {
  return useQuery({
    queryKey: gestesKey(recordingId),
    queryFn: () => api<GestesDuRecording>(`/recordings/${recordingId}/gestures`, { hubId }),
    retry: false,
  });
}

type Geste = { hubId: number; chemin: string; method: "POST" | "PATCH" | "DELETE"; body?: unknown };

export function useGesteDuRecording(recordingId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: Geste) => api<unknown>(`/recordings/${recordingId}/${g.chemin}`, { method: g.method, body: g.body, hubId: g.hubId }),
    onSettled: () => client.invalidateQueries({ queryKey: gestesKey(recordingId) }),
  });
}
