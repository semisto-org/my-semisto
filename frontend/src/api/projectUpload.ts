import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";
import { sendFile, PROJECT_FILE_MAX_SIZE } from "./directUpload";
import { DOCUMENTS_LISTS } from "./projectDocument";
import type { RecordingThread, Person } from "./recordingThread";

// Les fichiers d'un coffre « Docs & fichiers » (app/models/fichier_du_projet.rb),
// résolus dans le hub du projet :
//   · GET   /my/projects/:id/uploads/:uploadId : la page ;
//   · PATCH /my/projects/:id/uploads/:uploadId : renommer, légender, annoter ;
//   · POST  /my/projects/:id/uploads/:uploadId/replace : nouvelle version ;
//   · POST  /my/projects/:id/uploads : déposer dans un dossier.
// Les octets partent par l'envoi direct (POST /direct_uploads, dans le hub du
// projet) ; seuls les `signed_id` passent ici.

export type SignFile = {
  filename: string;
  content_type: string;
  byte_size: number;
  checksum: string;
  download_url: string | null;
  preview_url?: string | null;
  expires_at: string;
};

export type ProjectFile = RecordingThread & {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  dossier: { id: number; title: string };
  fichier: {
    id: number;
    title: string;
    status: string;
    auteur: Person | null;
    created_at: string;
    caption: string | null;
    notes_html: string | null;
    file: SignFile | null;
    transcribable: boolean;
  };
  versions: { id: number; filename: string | null; auteur: Person | null; created_at: string; file: SignFile | null }[];
  voisins: { precedent: { id: number; title: string } | null; suivant: { id: number; title: string } | null };
  edit: { notes_editable: boolean; notes_source_html: string | null } | null;
};

export const linkOfFile = (projectId: number, uploadId: number) => `/projects/${projectId}/documents/file/${uploadId}`;
export const fileSendLink = (projectId: number, folderId: number) => `/projects/${projectId}/documents/files/new?folder=${folderId}`;
export const projectUploadKey = (projectId: number, uploadId: number) => ["project-upload", projectId, uploadId] as const;

// Le plafond de la v1 (5 Go), par l'envoi direct `project_upload` réservé à l'équipe.
export { PROJECT_FILE_MAX_SIZE };
export type SendingStep = "empreinte" | "envoi";

export function useProjectFile(projectId: number, uploadId: number) {
  return useQuery<ProjectFile>({
    queryKey: projectUploadKey(projectId, uploadId),
    queryFn: ({ signal }) => api<{ project_upload: ProjectFile }>(`/my/projects/${projectId}/uploads/${uploadId}`, { signal }).then((r) => r.project_upload),
    enabled: Number.isInteger(projectId) && projectId > 0 && Number.isInteger(uploadId) && uploadId > 0,
  });
}

function useFilePage<V>(projectId: number, uploadId: number, call: (v: V) => Promise<{ project_upload: ProjectFile }>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: (r) => client.setQueryData(projectUploadKey(projectId, uploadId), r.project_upload),
    onSettled: () => Promise.all(DOCUMENTS_LISTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useEditFile(projectId: number, uploadId: number) {
  return useFilePage(projectId, uploadId, (d: { title: string; caption: string; notes?: string }) =>
    api<{ project_upload: ProjectFile }>(`/my/projects/${projectId}/uploads/${uploadId}`, {
      method: "PATCH",
      body: { title: d.title, caption: d.caption, ...(d.notes === undefined ? {} : { notes: d.notes }) },
    }),
  );
}

export function useReplaceFile(projectId: number, uploadId: number) {
  return useFilePage(projectId, uploadId, async (d: { fichier: File; hubId: number; progres?: (f: number) => void; etape?: (e: SendingStep) => void; signal?: AbortSignal }) => {
    const signedId = await sendFile(d.fichier, { hubId: d.hubId, progres: d.progres, etape: d.etape, signal: d.signal, usage: "project_upload" });
    return api<{ project_upload: ProjectFile }>(`/my/projects/${projectId}/uploads/${uploadId}/replace`, {
      method: "POST",
      body: { signed_id: signedId },
    });
  });
}

export type Upload = {
  vaultId: number;
  hubId: number;
  fichiers: File[];
  caption: string;
  progres?: (index: number, fraction: number) => void;
  etape?: (index: number, step: SendingStep) => void;
  // Annuler l'envoi : rien n'est posé dans le dossier (les octets déjà partis ne s'attachent à rien).
  signal?: AbortSignal;
};
export type UploadResult = { poses: { id: number; title: string }[]; echecs: { nom: string; code: string }[] };

// Chaque fichier part seul : un fichier trop lourd ou une coupure n'empêche pas
// les autres d'arriver (#815). Le serveur dit ensuite lesquels il a posés.
export function useDropFiles(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({ vaultId, hubId, fichiers: files, caption, progres: progress, etape: step, signal }: Upload): Promise<UploadResult> => {
      const sent: { signedId: string; nom: string }[] = [];
      const failures: UploadResult["echecs"] = [];
      for (const [i, f] of files.entries()) {
        try {
          sent.push({
            signedId: await sendFile(f, { hubId, signal, usage: "project_upload", progres: (x) => progress?.(i, x), etape: (t) => step?.(i, t) }),
            nom: f.name,
          });
        } catch (e) {
          if (signal?.aborted) throw new DOMException("Envoi annulé", "AbortError");
          failures.push({ nom: f.name, code: e instanceof ApiError ? e.code : "upload_failed" });
        }
      }
      if (sent.length === 0) return { poses: [], echecs: failures };
      try {
        const r = await api<{ uploads: { id: number; title: string }[]; failures: { signed_id: string; code: string }[] }>(`/my/projects/${projectId}/uploads`, {
          method: "POST",
          body: { vault_id: vaultId, signed_ids: sent.map((e) => e.signedId), caption },
        });
        const nameOf = (id: string) => sent.find((x) => x.signedId === id)?.nom ?? "Un fichier";
        return { poses: r.uploads, echecs: [...failures, ...r.failures.map((f) => ({ nom: nameOf(f.signed_id), code: f.code }))] };
      } catch (e) {
        // Aucun fichier posé : le corps dit pourquoi, fichier par fichier.
        if (e instanceof ApiError && e.code === "no_file_added") {
          const refusal = (e.details.failures ?? []) as { signed_id: string; code: string }[];
          const reason = (id: string) => refusal.find((f) => f.signed_id === id)?.code ?? "upload_failed";
          return { poses: [], echecs: [...failures, ...sent.map((x) => ({ nom: x.nom, code: reason(x.signedId) }))] };
        }
        throw e;
      }
    },
    onSettled: () => Promise.all(DOCUMENTS_LISTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}
