import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { NoteVocale } from "./messagerie";
import { api } from "./client";
import { projectHomeKey, type AccueilDuProjet, type LigneApercu } from "./projectHome";
import type { CategorieMessage } from "./projectMessages";
import type { CommentaireDuRecording as CommentaireDuMessage, LecteursDuRecording, Personne, ReferenceDuRecording } from "./recordingThread";

// GET /api/v1/my/projects/:id/messages/:messageId : la page d'un message,
// résolue dans le hub du projet (app/models/message_du_projet.rb). Les
// `body_html` sont rendus et assainis par ActionText côté serveur : c'est le
// seul HTML que l'écran injecte.

export type { Personne, CommentaireDuRecording as CommentaireDuMessage } from "./recordingThread";
export { texteEnHtml } from "./recordingThread";

export type MessageDuProjet = {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  tableau: { id: number; title: string; premier: boolean };
  message: {
    id: number;
    title: string;
    status: string;
    category: CategorieMessage | null;
    auteur: Personne | null;
    created_at: string;
    body_html: string | null;
    epingle: boolean;
    note_vocale: NoteVocale | null;
  };
  commentaires: CommentaireDuMessage[];
  commentaires_clos: boolean;
  boosts: { id: number; content: string; auteur: Personne | null }[];
  abonnes: Personne[];
  abonne: boolean;
  // « Vu par » et « Pas encore vu » (v1 `shared/_readers`).
  lecteurs?: LecteursDuRecording;
  // « Références » : les endroits qui lient ce message, que je peux voir.
  references?: ReferenceDuRecording[];
  // « Modifier » : null quand je ne peux pas (ni auteur ni admin du hub, ou
  // projet en lecture seule). Le corps ne se reprend dans l'éditeur que s'il
  // n'a pas de pièce jointe (`body_editable`).
  edit: EditionDuMessage | null;
};

// Une catégorie proposée au composeur ; `news` : « Nouvelles du mois », qui
// part à tous les membres (le bandeau le dit au moment du choix).
export type CategorieProposee = { id: number; label: string; news: boolean };

export type EditionDuMessage = {
  body_editable: boolean;
  body_source_html: string | null;
  categories: CategorieProposee[];
};

// GET /api/v1/my/projects/:id/messages/new : le composeur (app/models/message_composer.rb).
export type ComposeurMessage = {
  project: { id: number; name: string; hub_id: number };
  board: { id: number; title: string };
  categories: CategorieProposee[];
  subscribers: { id: number; name: string }[];
  people: { id: number; name: string }[];
  // Mon brouillon rouvert (`?brouillon=`), absent sinon.
  draft?: BrouillonRepris;
};

// Un brouillon rouvert dans un composeur, tel que GET /drafts le décrit.
export type BrouillonRepris = {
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

export const projectMessageKey = (projetId: number, messageId: number) => ["project-message", projetId, messageId] as const;

export function useMessageDuProjet(projetId: number, messageId: number) {
  return useQuery<MessageDuProjet>({
    queryKey: projectMessageKey(projetId, messageId),
    queryFn: ({ signal }) =>
      api<{ project_message: MessageDuProjet }>(`/my/projects/${projetId}/messages/${messageId}`, { signal }).then((r) => r.project_message),
    enabled: Number.isInteger(projetId) && projetId > 0 && Number.isInteger(messageId) && messageId > 0,
  });
}

export function useComposeurMessage(projetId: number, tableauId: string | null, brouillonId: string | null = null) {
  const q = new URLSearchParams();
  if (tableauId) q.set("board_id", tableauId);
  if (brouillonId) q.set("draft_id", brouillonId);
  const qs = q.toString();
  return useQuery<ComposeurMessage>({
    queryKey: ["project-message-composer", projetId, tableauId, brouillonId],
    queryFn: ({ signal }) =>
      api<{ message_composer: ComposeurMessage }>(`/my/projects/${projetId}/messages/new${qs ? `?${qs}` : ""}`, { signal }).then(
        (r) => r.message_composer,
      ),
    enabled: Number.isInteger(projetId) && projetId > 0,
    // Le composeur ne se recharge pas sous les doigts de qui écrit.
    refetchOnWindowFocus: false,
  });
}

export type NouveauMessage = {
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
export function useEcrireMessage(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: NouveauMessage) =>
      api<{ message?: { id: number }; draft?: { id: number; publish_at: string | null } }>(`/my/projects/${projetId}/messages`, {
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
      void client.invalidateQueries({ queryKey: ["project-messages", projetId] });
      void client.invalidateQueries({ queryKey: ["mes-brouillons"] });
    },
  });
}

// Un geste sur le message : la page ET l'onglet (compteur de commentaires,
// pastille « non lu ») se rechargent. Rendre la promesse d'invalidation garde
// la mutation « en cours » jusqu'à ce que la page soit à jour.
function useGeste<V>(projetId: number, messageId: number, appel: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["project-messages", projetId] });
      return client.invalidateQueries({ queryKey: projectMessageKey(projetId, messageId) });
    },
  });
}

export function useModifierMessage(projetId: number, messageId: number) {
  return useGeste(projetId, messageId, (m: { title: string; body?: string; categoryId: number | null; noteVocale?: string | null; retirerNote?: boolean }) =>
    api(`/my/projects/${projetId}/messages/${messageId}`, {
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

export function useEpingler(projetId: number, messageId: number) {
  return useGeste(projetId, messageId, (epingler: boolean) =>
    api(`/my/projects/${projetId}/messages/${messageId}/pin`, { method: epingler ? "POST" : "DELETE" }),
  );
}

// Archiver et restaurer passent par la spine, avec le hub du projet.
export function useArchiver(projetId: number, messageId: number) {
  return useGeste(projetId, messageId, (a: { hubId: number; archiver: boolean }) =>
    api(`/recordings/${messageId}/${a.archiver ? "archive" : "restore"}`, { method: "POST", hubId: a.hubId }),
  );
}

// La corbeille : la page n'existe plus ensuite, seul l'onglet se recharge
// (recharger la page répondrait 404).
export function useMettreALaCorbeille(projetId: number, messageId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hubId: number) => api(`/recordings/${messageId}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      client.removeQueries({ queryKey: projectMessageKey(projetId, messageId) });
      return client.invalidateQueries({ queryKey: ["project-messages", projetId] });
    },
  });
}

// Ouvrir le message le marque lu, comme la page v1 : l'onglet change (la
// pastille « non lu ») et la page se relit, pour que « Vu par » compte la
// visite qui vient d'être notée, comme la v1 qui marque avant de rendre.
// The project home's Messages card drops its « nouveau » chip at once: its
// cached copy is flipped to read, so coming back never flashes the old chip,
// and it is then re-read from the server like the other screens.
export function useMarquerLu(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: { id: number; hubId: number }) => api(`/recordings/${m.id}/read`, { method: "POST", hubId: m.hubId }),
    onSuccess: (_r, m) => {
      client.setQueryData<AccueilDuProjet>(projectHomeKey(projetId), (accueil) => accueil && marquerLuDansLAccueil(accueil, m.id));
      return Promise.all([
        client.invalidateQueries({ queryKey: projectHomeKey(projetId) }),
        client.invalidateQueries({ queryKey: ["project-messages", projetId] }),
        client.invalidateQueries({ queryKey: projectMessageKey(projetId, m.id) }),
      ]);
    },
  });
}

// The home with one message preview marked read; untouched when it is not shown.
export function marquerLuDansLAccueil(accueil: AccueilDuProjet, messageId: number): AccueilDuProjet {
  const vue = (l: LigneApercu) => l.id === messageId && l.read === false;
  if (!accueil.outils.some((o) => o.kind === "message_board" && o.apercu.some(vue))) return accueil;
  return {
    ...accueil,
    outils: accueil.outils.map((o) =>
      o.kind === "message_board" ? { ...o, apercu: o.apercu.map((l) => (vue(l) ? { ...l, read: true } : l)) } : o,
    ),
  };
}
