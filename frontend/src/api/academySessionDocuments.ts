import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";
import { envoyerFichier } from "./envoiDirect";

// L'onglet « Documents » d'une session Academy (GET /my/academy/sessions/:id/documents,
// v1 `participant_lists/:id/documents`). Déposer : chaque fichier part d'abord
// par l'envoi direct (POST /direct_uploads), puis le lot se dépose
// (POST .../documents). Renommer : PATCH /participant_lists/:id/documents/:id.
// Retirer : DELETE /recordings/:id, la corbeille du projet.

export type SessionDocument = {
  recording_id: number;
  name: string;
  origin: "team" | "trainer";
  origin_label: string;
  bytes: number | null;
  uploaded_on: string | null;
  download_url: string | null;
};

export type DocumentGroup = { key: string; title: string; dates: string | null; documents: SessionDocument[] };

export type SessionDocumentsPage = {
  id: number;
  entete: EnteteSessionApi;
  can_write: boolean;
  total: number;
  max_bytes: number;
  sessions: { id: number; label: string }[];
  groups: DocumentGroup[];
};

const queryKey = (id: string | number) => ["academy", "documents", "session", String(id)] as const;

export function useSessionDocuments(id: string | undefined) {
  return useQuery({
    queryKey: queryKey(id ?? ""),
    queryFn: () => api<{ academy_session_documents: SessionDocumentsPage }>(`/my/academy/sessions/${id}/documents`).then((r) => r.academy_session_documents),
    enabled: Boolean(id),
  });
}

function useDocumentMutation<V, R>(sessionId: number, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    // Rendre la promesse garde le geste « en cours » jusqu'à la relecture.
    onSettled: () => client.invalidateQueries({ queryKey: queryKey(sessionId) }),
  });
}

export type Deposit = { files: File[]; sessionId: string; name: string; onProgress?: (fraction: number) => void };

export function useDepositDocuments(sessionId: number) {
  return useDocumentMutation(sessionId, async ({ files, sessionId: target, name, onProgress }: Deposit) => {
    const signedIds: string[] = [];
    for (const [i, file] of files.entries()) {
      signedIds.push(await envoyerFichier(file, { hubId: null, usage: "training_document", progres: (f) => onProgress?.((i + f) / files.length) }));
    }
    return api<{ count: number }>(`/my/academy/sessions/${sessionId}/documents`, {
      method: "POST",
      body: { files: signedIds, ...(target ? { session_id: Number(target) } : {}), ...(name.trim() ? { name: name.trim() } : {}) },
    });
  });
}

export function useRenameDocument(sessionId: number) {
  return useDocumentMutation(sessionId, ({ recordingId, name }: { recordingId: number; name: string }) =>
    api(`/participant_lists/${sessionId}/documents/${recordingId}`, { method: "PATCH", body: { name } }),
  );
}

export function useRemoveDocument(sessionId: number) {
  return useDocumentMutation(sessionId, (recordingId: number) => api(`/recordings/${recordingId}`, { method: "DELETE" }));
}
