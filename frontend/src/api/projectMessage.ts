import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { CategorieMessage } from "./projectMessages";

// GET /api/v1/my/projects/:id/messages/:messageId : la page d'un message,
// résolue dans le hub du projet (app/models/message_du_projet.rb). Les
// `body_html` sont rendus et assainis par ActionText côté serveur : c'est le
// seul HTML que l'écran injecte.

export type Personne = { id: number | null; name: string };

export type CommentaireDuMessage = {
  id: number;
  auteur: Personne | null;
  created_at: string;
  body_html: string | null;
  nature: "internal" | "reply" | "inbound";
  note_vocale: boolean;
};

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
    note_vocale: boolean;
  };
  commentaires: CommentaireDuMessage[];
  commentaires_clos: boolean;
  boosts: { id: number; content: string; auteur: Personne | null }[];
  abonnes: Personne[];
  abonne: boolean;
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

export function useComposeurMessage(projetId: number, tableauId: string | null) {
  return useQuery<ComposeurMessage>({
    queryKey: ["project-message-composer", projetId, tableauId],
    queryFn: ({ signal }) =>
      api<{ message_composer: ComposeurMessage }>(
        `/my/projects/${projetId}/messages/new${tableauId ? `?board_id=${encodeURIComponent(tableauId)}` : ""}`,
        { signal },
      ).then((r) => r.message_composer),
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
        },
      }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["project-messages", projetId] }),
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

export function useCommenter(projetId: number, messageId: number) {
  return useGeste(projetId, messageId, (c: { hubId: number; texte: string }) =>
    api(`/recordings/${messageId}/comments`, { method: "POST", body: { body: texteEnHtml(c.texte) }, hubId: c.hubId }),
  );
}

export function useSuivre(projetId: number, messageId: number) {
  return useGeste(projetId, messageId, (s: { hubId: number; suivre: boolean }) =>
    api(`/recordings/${messageId}/subscription`, { method: s.suivre ? "POST" : "DELETE", hubId: s.hubId }),
  );
}

export function useModifierMessage(projetId: number, messageId: number) {
  return useGeste(projetId, messageId, (m: { title: string; body?: string; categoryId: number | null }) =>
    api(`/my/projects/${projetId}/messages/${messageId}`, {
      method: "PATCH",
      body: { title: m.title, category_id: m.categoryId, ...(m.body === undefined ? {} : { body: m.body }) },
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

// Ouvrir le message le marque lu, comme la page v1 : seul l'onglet change
// (la pastille « non lu »), la page n'a rien à recharger.
export function useMarquerLu(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: { id: number; hubId: number }) => api(`/recordings/${m.id}/read`, { method: "POST", hubId: m.hubId }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["project-messages", projetId] }),
  });
}

const echapper = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");

// Les adresses web deviennent des liens ; la ponctuation qui les suit reste du texte.
function lier(ligne: string) {
  return ligne
    .split(/(https?:\/\/[^\s<>"']+)/g)
    .map((morceau, i) => {
      if (i % 2 === 0) return echapper(morceau);
      const reste = morceau.match(/[.,;:!?)\]]+$/)?.[0] ?? "";
      const url = reste ? morceau.slice(0, -reste.length) : morceau;
      return `<a href="${echapper(url)}">${echapper(url)}</a>${echapper(reste)}`;
    })
    .join("");
}

// Le texte du champ, en HTML minimal : un paragraphe par bloc séparé d'une
// ligne vide, un retour à la ligne dans un bloc, des liens pour les adresses.
// Tout le reste est échappé ; le serveur assainit de toute façon au rendu.
export function texteEnHtml(texte: string): string {
  return texte
    .replace(/\r\n?/g, "\n")
    .trim()
    .split(/\n\s*\n/)
    .map((bloc) => `<p>${bloc.split("\n").map(lier).join("<br>")}</p>`)
    .join("");
}
