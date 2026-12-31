import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { VoiceNote } from "./messaging";
import { api } from "./client";
import { projectHomeKey, type ProjectHome, type PreviewRow } from "./projectHome";
import type { MessageCategory } from "./projectMessages";
import type { RecordingComment as MessageComment, RecordingReaders, Person, RecordingReference } from "./recordingThread";

// GET /api/v1/my/projects/:id/messages/:messageId : la page d'un message,
// résolue dans le hub du projet (app/models/project_message.rb). Les
// `body_html` sont rendus et assainis par ActionText côté serveur : c'est le
// seul HTML que l'écran injecte.

export type { Person, RecordingComment as MessageComment } from "./recordingThread";
export { textInHtml } from "./recordingThread";

export type ProjectMessage = {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  tableau: { id: number; title: string; premier: boolean };
  message: {
    id: number;
    title: string;
    status: string;
    category: MessageCategory | null;
    author: Person | null;
    created_at: string;
    body_html: string | null;
    pinned: boolean;
    voice_note: VoiceNote | null;
  };
  commentaires: MessageComment[];
  boosts: { id: number; content: string; author: Person | null }[];
  subscribers: Person[];
  abonne: boolean;
  // « Vu par » et « Pas encore vu » (v1 `shared/_readers`).
  lecteurs?: RecordingReaders;
  // « Références » : les endroits qui lient ce message, que je peux voir.
  references?: RecordingReference[];
  // « Modifier » : null quand je ne peux pas (ni auteur ni admin du hub, ou
  // projet en lecture seule). Le corps ne se reprend dans l'éditeur que s'il
  // n'a pas de pièce jointe (`body_editable`).
  edit: MessageEditing | null;
};

// Une catégorie proposée au composeur ; `news` : « Nouvelles du mois », qui
// part à tous les membres (le bandeau le dit au moment du choix).
export type ProposedCategory = { id: number; label: string; news: boolean };

export type MessageEditing = {
  body_editable: boolean;
  body_source_html: string | null;
  categories: ProposedCategory[];
};

// GET /api/v1/my/projects/:id/messages/new : le composeur (app/models/message_composer.rb).
export type MessageComposer = {
  project: { id: number; name: string; hub_id: number };
  board: { id: number; title: string };
  categories: ProposedCategory[];
  subscribers: { id: number; name: string }[];
  people: { id: number; name: string }[];
  // Mon brouillon rouvert (`?draft=`), absent sinon.
  draft?: ResumedDraft;
};

// Un brouillon rouvert dans un composeur, tel que GET /drafts le décrit.
export type ResumedDraft = {
  id: number;
  title: string | null;
  body: string;
  publish_at: string | null;
  message_category_id: number | null;
  notify_mode: ModeNotification | null;
  notify_user_ids: number[];
  // Le fuseau du hub (IANA), où la date de programmation se lit et se saisit.
  time_zone?: string;
};

export type ModeNotification = "subscribers" | "selected" | "none";

export const projectMessageKey = (projectId: number, messageId: number) => ["project-message", projectId, messageId] as const;

export function useProjectMessage(projectId: number, messageId: number) {
  return useQuery<ProjectMessage>({
    queryKey: projectMessageKey(projectId, messageId),
    queryFn: ({ signal }) =>
      api<{ project_message: ProjectMessage }>(`/my/projects/${projectId}/messages/${messageId}`, { signal }).then((r) => r.project_message),
    enabled: Number.isInteger(projectId) && projectId > 0 && Number.isInteger(messageId) && messageId > 0,
  });
}

export function useMessageComposer(projectId: number, tableId: string | null, draftId: string | null = null) {
  const q = new URLSearchParams();
  if (tableId) q.set("board_id", tableId);
  if (draftId) q.set("draft_id", draftId);
  const qs = q.toString();
  return useQuery<MessageComposer>({
    queryKey: ["project-message-composer", projectId, tableId, draftId],
    queryFn: ({ signal }) =>
      api<{ message_composer: MessageComposer }>(`/my/projects/${projectId}/messages/new${qs ? `?${qs}` : ""}`, { signal }).then(
        (r) => r.message_composer,
      ),
    enabled: Number.isInteger(projectId) && projectId > 0,
    // Le composeur ne se recharge pas sous les doigts de qui écrit.
    refetchOnWindowFocus: false,
  });
}

export type NewMessage = {
  boardId: number;
  title: string;
  body: string;
  categoryId: number | null;
  notify: ModeNotification;
  notifyUserIds: number[];
  action: "publish" | "draft" | "schedule";
  publishAt?: string;
  // Reprendre ce brouillon plutôt qu'en créer un.
  draftId?: number;
  // La note vocale du corps (`signed_id` d'un envoi direct) : à la publication seulement.
  noteVocale?: string | null;
};

// Publier, enregistrer le brouillon ou programmer : l'onglet se recharge
// (nouveau message, « Continuer la rédaction »).
export function useWriteMessage(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: NewMessage) =>
      api<{ message?: { id: number }; draft?: { id: number; publish_at: string | null } }>(`/my/projects/${projectId}/messages`, {
        method: "POST",
        body: {
          board_id: m.boardId,
          title: m.title,
          body: m.body,
          category_id: m.categoryId,
          notify: m.notify,
          notify_user_ids: m.notify === "selected" ? m.notifyUserIds : [],
          commit_action: m.action,
          publish_at: m.action === "schedule" ? m.publishAt : undefined,
          draft_id: m.draftId,
          voice_note: m.noteVocale ?? undefined,
        },
      }),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: ["project-messages", projectId] });
      void client.invalidateQueries({ queryKey: ["mes-brouillons"] });
    },
  });
}

// Un geste sur le message : la page ET l'onglet (compteur de commentaires,
// pastille « non lu ») se rechargent. Rendre la promesse d'invalidation garde
// la mutation « en cours » jusqu'à ce que la page soit à jour.
function useAction<V>(projectId: number, messageId: number, call: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["project-messages", projectId] });
      return client.invalidateQueries({ queryKey: projectMessageKey(projectId, messageId) });
    },
  });
}

export function useEditMessage(projectId: number, messageId: number) {
  return useAction(projectId, messageId, (m: { title: string; body?: string; categoryId: number | null; noteVocale?: string | null; retirerNote?: boolean }) =>
    api(`/my/projects/${projectId}/messages/${messageId}`, {
      method: "PATCH",
      body: {
        title: m.title,
        category_id: m.categoryId,
        ...(m.body === undefined ? {} : { body: m.body }),
        // Une nouvelle note remplace l'ancienne ; « Retirer » la supprime.
        ...(m.noteVocale ? { voice_note: m.noteVocale } : m.retirerNote ? { remove_voice_note: true } : {}),
      },
    }),
  );
}

export function usePin(projectId: number, messageId: number) {
  return useAction(projectId, messageId, (pin: boolean) =>
    api(`/my/projects/${projectId}/messages/${messageId}/pin`, { method: pin ? "POST" : "DELETE" }),
  );
}

// Archiver et restaurer passent par la spine, avec le hub du projet.
export function useArchive(projectId: number, messageId: number) {
  return useAction(projectId, messageId, (a: { hubId: number; archiver: boolean }) =>
    api(`/recordings/${messageId}/${a.archiver ? "archive" : "restore"}`, { method: "POST", hubId: a.hubId }),
  );
}

// La corbeille : la page n'existe plus ensuite, seul l'onglet se recharge
// (recharger la page répondrait 404).
export function usePutToTrash(projectId: number, messageId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hubId: number) => api(`/recordings/${messageId}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      client.removeQueries({ queryKey: projectMessageKey(projectId, messageId) });
      return client.invalidateQueries({ queryKey: ["project-messages", projectId] });
    },
  });
}

// Ouvrir le message le marque lu, comme la page v1 : l'onglet change (la
// pastille « non lu ») et la page se relit, pour que « Vu par » compte la
// visite qui vient d'être notée, comme la v1 qui marque avant de rendre.
// The project home's Messages card drops its « nouveau » chip at once: its
// cached copy is flipped to read, so coming back never flashes the old chip,
// and it is then re-read from the server like the other screens.
export function useMarkRead(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: { id: number; hubId: number }) => api(`/recordings/${m.id}/read`, { method: "POST", hubId: m.hubId }),
    onSuccess: (_r, m) => {
      client.setQueryData<ProjectHome>(projectHomeKey(projectId), (home) => home && markReadInHome(home, m.id));
      return Promise.all([
        client.invalidateQueries({ queryKey: projectHomeKey(projectId) }),
        client.invalidateQueries({ queryKey: ["project-messages", projectId] }),
        client.invalidateQueries({ queryKey: projectMessageKey(projectId, m.id) }),
      ]);
    },
  });
}

// The home with one message preview marked read; untouched when it is not shown.
export function markReadInHome(home: ProjectHome, messageId: number): ProjectHome {
  const view = (l: PreviewRow) => l.id === messageId && l.read === false;
  if (!home.outils.some((o) => o.kind === "message_board" && o.apercu.some(view))) return home;
  return {
    ...home,
    outils: home.outils.map((o) =>
      o.kind === "message_board" ? { ...o, apercu: o.apercu.map((l) => (view(l) ? { ...l, read: true } : l)) } : o,
    ),
  };
}
