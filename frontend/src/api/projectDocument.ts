import type { BrouillonRepris } from "./projectMessage";
import type { NoteVocale } from "./messagerie";
import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { FilDuRecording, Personne } from "./recordingThread";

// Les documents d'un coffre « Docs & fichiers » (app/models/document_du_projet.rb,
// app/models/document_composer.rb), résolus dans le hub du projet :
//   · GET   /my/projects/:id/documents/:documentId : la page ;
//   · PATCH /my/projects/:id/documents/:documentId : modifier ;
//   · GET   /my/projects/:id/documents/new : le composeur ;
//   · POST  /my/projects/:id/documents : publier, brouillon, programmer.
// Les `body_html` sont rendus et assainis côté serveur : c'est le seul HTML
// que l'écran injecte.

export type DocumentDuProjet = FilDuRecording & {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  dossier: { id: number; title: string };
  document: {
    id: number;
    title: string;
    status: string;
    auteur: Personne | null;
    created_at: string;
    body_html: string | null;
    note_vocale: NoteVocale | null;
  };
  versions: { id: number; auteur: Personne | null; created_at: string; body_html: string }[];
  // « Modifier » : null quand je n'écris pas dans le projet. Le corps ne se
  // reprend dans l'éditeur que s'il n'a pas de pièce jointe.
  edit: { body_editable: boolean; body_source_html: string | null } | null;
};

export type ComposeurDocument = {
  project: { id: number; name: string; hub_id: number };
  vault: { id: number; title: string };
  subscribers: { id: number; name: string }[];
  people: { id: number; name: string }[];
  // Mon brouillon rouvert (`?brouillon=`), absent sinon.
  draft?: BrouillonRepris;
};

// Les adresses des écrans v2 d'un coffre.
export const lienDuDocument = (projetId: number, documentId: number) => `/projets/${projetId}/documents/document/${documentId}`;
export const lienDuDossier = (projetId: number, dossierId: number) => `/projets/${projetId}/documents/${dossierId}`;
export const lienNouveauDocument = (projetId: number, dossierId: number) => `/projets/${projetId}/documents/nouveau?dossier=${dossierId}`;
// Les Documents d'Academy montent le coffre du projet du pôle dans la lentille (`/academy/documents`) : les gestes qui
// quittent la liste (nouveau document, fichiers, lien cloud, dossier) y reviennent par `?retour=academy`, comme le
// `retour=academio` de la v1. Le paramètre ne choisit qu'une page de l'app, jamais une adresse libre.
export const RETOUR_ACADEMY = "academy";
export const avecRetourAcademy = (lien: string, actif: boolean) => (actif ? `${lien}${lien.includes("?") ? "&" : "?"}retour=${RETOUR_ACADEMY}` : lien);
export const lienDuDossierOuDeLaLentille = (projetId: number, dossierId: number, params: URLSearchParams) =>
  params.get("retour") === RETOUR_ACADEMY ? `/academy/documents/${dossierId}` : lienDuDossier(projetId, dossierId);
// Reprendre mon brouillon de ce dossier dans le composeur.
export const lienBrouillonDocument = (projetId: number, dossierId: number, brouillonId: number) =>
  `${lienNouveauDocument(projetId, dossierId)}&brouillon=${brouillonId}`;

export const projectDocumentKey = (projetId: number, documentId: number) => ["project-document", projetId, documentId] as const;
// Les listes à recharger après un geste : l'onglet Documents (tous ses dossiers)
// et mes brouillons.
export const LISTES_DOCUMENTS = [["coffre-dossier"], ["brouillons"], ["mes-brouillons"]] as const;

export function useDocumentDuProjet(projetId: number, documentId: number) {
  return useQuery<DocumentDuProjet>({
    queryKey: projectDocumentKey(projetId, documentId),
    queryFn: ({ signal }) =>
      api<{ project_document: DocumentDuProjet }>(`/my/projects/${projetId}/documents/${documentId}`, { signal }).then((r) => r.project_document),
    enabled: Number.isInteger(projetId) && projetId > 0 && Number.isInteger(documentId) && documentId > 0,
  });
}

export function useComposeurDocument(projetId: number, dossierId: string | null, brouillonId: string | null = null) {
  const q = new URLSearchParams();
  if (dossierId) q.set("vault_id", dossierId);
  if (brouillonId) q.set("draft_id", brouillonId);
  const qs = q.toString();
  return useQuery<ComposeurDocument>({
    queryKey: ["project-document-composer", projetId, dossierId, brouillonId],
    queryFn: ({ signal }) =>
      api<{ document_composer: ComposeurDocument }>(`/my/projects/${projetId}/documents/new${qs ? `?${qs}` : ""}`, { signal }).then(
        (r) => r.document_composer,
      ),
    enabled: Number.isInteger(projetId) && projetId > 0,
    // Le composeur ne se recharge pas sous les doigts de qui écrit.
    refetchOnWindowFocus: false,
  });
}

export type NouveauDocument = {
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

export function useEcrireDocument(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: NouveauDocument) =>
      api<{ document?: { id: number }; draft?: { id: number; publish_at: string | null } }>(`/my/projects/${projetId}/documents`, {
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
    onSuccess: () => Promise.all(LISTES_DOCUMENTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useModifierDocument(projetId: number, documentId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: { title: string; body?: string; noteVocale?: string | null; retirerNote?: boolean }) =>
      api(`/my/projects/${projetId}/documents/${documentId}`, {
        method: "PATCH",
        body: {
          title: d.title,
          ...(d.body === undefined ? {} : { body: d.body }),
          ...(d.noteVocale ? { voice_note: d.noteVocale } : d.retirerNote ? { remove_voice_note: true } : {}),
        },
      }),
    onSettled: () => Promise.all([projectDocumentKey(projetId, documentId), ...LISTES_DOCUMENTS].map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useMarquerDocumentLu() {
  return useMutation({
    mutationFn: (d: { id: number; hubId: number }) => api(`/recordings/${d.id}/read`, { method: "POST", hubId: d.hubId }),
  });
}
