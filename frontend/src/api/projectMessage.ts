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
};

export const projectMessageKey = (projetId: number, messageId: number) => ["project-message", projetId, messageId] as const;

export function useMessageDuProjet(projetId: number, messageId: number) {
  return useQuery<MessageDuProjet>({
    queryKey: projectMessageKey(projetId, messageId),
    queryFn: ({ signal }) =>
      api<{ project_message: MessageDuProjet }>(`/my/projects/${projetId}/messages/${messageId}`, { signal }).then((r) => r.project_message),
    enabled: Number.isInteger(projetId) && projetId > 0 && Number.isInteger(messageId) && messageId > 0,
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
