import type { ResumedDraft } from "./projectMessage";
import type { VoiceNote } from "./messaging";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { RecordingThread, Person } from "./recordingThread";

// Les documents d'un coffre « Docs & fichiers » (app/models/document_du_projet.rb,
// app/models/document_composer.rb), résolus dans le hub du projet :
//   · GET   /my/projects/:id/documents/:documentId : la page ;
//   · PATCH /my/projects/:id/documents/:documentId : modifier ;
//   · GET   /my/projects/:id/documents/new : le composeur ;
//   · POST  /my/projects/:id/documents : publier, brouillon, programmer.
// Les `body_html` sont rendus et assainis côté serveur : c'est le seul HTML
// que l'écran injecte.

export type ProjectDocument = RecordingThread & {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  dossier: { id: number; title: string };
  document: {
    id: number;
    title: string;
    status: string;
    auteur: Person | null;
    created_at: string;
    body_html: string | null;
    note_vocale: VoiceNote | null;
  };
  versions: { id: number; auteur: Person | null; created_at: string; body_html: string }[];
  // « Modifier » : null quand je n'écris pas dans le projet. Le corps ne se
  // reprend dans l'éditeur que s'il n'a pas de pièce jointe.
  edit: { body_editable: boolean; body_source_html: string | null } | null;
};

export type DocumentComposer = {
  project: { id: number; name: string; hub_id: number };
  vault: { id: number; title: string };
  subscribers: { id: number; name: string }[];
  people: { id: number; name: string }[];
  // Mon brouillon rouvert (`?draft=`), absent sinon.
  draft?: ResumedDraft;
};

// Les adresses des écrans v2 d'un coffre.
export const linkOfDocument = (projectId: number, documentId: number) => `/projects/${projectId}/documents/document/${documentId}`;
export const folderLink = (projectId: number, folderId: number) => `/projects/${projectId}/documents/${folderId}`;
export const newDocumentLink = (projectId: number, folderId: number) => `/projects/${projectId}/documents/new?folder=${folderId}`;
// Les Documents d'Academy montent le coffre du projet du pôle dans la lentille (`/academy/documents`) : les gestes qui
// quittent la liste (nouveau document, fichiers, lien cloud, dossier) y reviennent par `?return_to=academy`, comme le
// `retour=academio` of v1. Le paramètre ne choisit qu'une page de l'app, jamais une adresse libre.
export const ACADEMY_BACK = "academy";
export const withAcademyBack = (link: string, active: boolean) => (active ? `${link}${link.includes("?") ? "&" : "?"}return_to=${ACADEMY_BACK}` : link);
export const folderLinkOrLens = (projectId: number, folderId: number, params: URLSearchParams) =>
  params.get("return_to") === ACADEMY_BACK ? `/academy/documents/${folderId}` : folderLink(projectId, folderId);
// Reprendre mon brouillon de ce dossier dans le composeur.
export const documentDraftLink = (projectId: number, folderId: number, draftId: number) =>
  `${newDocumentLink(projectId, folderId)}&draft=${draftId}`;

export const projectDocumentKey = (projectId: number, documentId: number) => ["project-document", projectId, documentId] as const;
// Les listes à recharger après un geste : l'onglet Documents (tous ses dossiers)
// et mes brouillons.
export const DOCUMENTS_LISTS = [["coffre-dossier"], ["brouillons"], ["mes-brouillons"]] as const;

export function useProjectDocument(projectId: number, documentId: number) {
  return useQuery<ProjectDocument>({
    queryKey: projectDocumentKey(projectId, documentId),
    queryFn: ({ signal }) =>
      api<{ project_document: ProjectDocument }>(`/my/projects/${projectId}/documents/${documentId}`, { signal }).then((r) => r.project_document),
    enabled: Number.isInteger(projectId) && projectId > 0 && Number.isInteger(documentId) && documentId > 0,
  });
}

export function useDocumentComposer(projectId: number, folderId: string | null, draftId: string | null = null) {
  const q = new URLSearchParams();
  if (folderId) q.set("vault_id", folderId);
  if (draftId) q.set("draft_id", draftId);
  const qs = q.toString();
  return useQuery<DocumentComposer>({
    queryKey: ["project-document-composer", projectId, folderId, draftId],
    queryFn: ({ signal }) =>
      api<{ document_composer: DocumentComposer }>(`/my/projects/${projectId}/documents/new${qs ? `?${qs}` : ""}`, { signal }).then(
        (r) => r.document_composer,
      ),
    enabled: Number.isInteger(projectId) && projectId > 0,
    // Le composeur ne se recharge pas sous les doigts de qui écrit.
    refetchOnWindowFocus: false,
  });
}

export type NewDocument = {
  vaultId: number;
  title: string;
  body: string;
  notify: "subscribers" | "selected" | "none";
  notifyUserIds: number[];
  action: "publish" | "draft" | "schedule";
  publishAt?: string;
  // Reprendre ce brouillon plutôt qu'en créer un.
  draftId?: number;
  // La note vocale du corps (`signed_id` d'un envoi direct) : à la publication seulement.
  noteVocale?: string | null;
};

export function useWriteDocument(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: NewDocument) =>
      api<{ document?: { id: number }; draft?: { id: number; publish_at: string | null } }>(`/my/projects/${projectId}/documents`, {
        method: "POST",
        body: {
          vault_id: d.vaultId,
          title: d.title,
          body: d.body,
          notify: d.notify,
          notify_user_ids: d.notify === "selected" ? d.notifyUserIds : [],
          commit_action: d.action,
          publish_at: d.action === "schedule" ? d.publishAt : undefined,
          draft_id: d.draftId,
          voice_note: d.noteVocale ?? undefined,
        },
      }),
    onSuccess: () => Promise.all(DOCUMENTS_LISTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useEditDocument(projectId: number, documentId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: { title: string; body?: string; noteVocale?: string | null; retirerNote?: boolean }) =>
      api(`/my/projects/${projectId}/documents/${documentId}`, {
        method: "PATCH",
        body: {
          title: d.title,
          ...(d.body === undefined ? {} : { body: d.body }),
          ...(d.noteVocale ? { voice_note: d.noteVocale } : d.retirerNote ? { remove_voice_note: true } : {}),
        },
      }),
    onSettled: () => Promise.all([projectDocumentKey(projectId, documentId), ...DOCUMENTS_LISTS].map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useMarkReadDocument() {
  return useMutation({
    mutationFn: (d: { id: number; hubId: number }) => api(`/recordings/${d.id}/read`, { method: "POST", hubId: d.hubId }),
  });
}
