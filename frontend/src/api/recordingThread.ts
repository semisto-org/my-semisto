import { useMutation, useQueryClient, type QueryKey } from "@tanstack/react-query";
import type { NoteVocale } from "./messagerie";
import { api } from "./client";

// Le fil d'un recording (commentaires, boosts, abonnés), tel que le rendent les
// pages v2 d'un message et d'un document (app/models/fil_du_recording.rb), et
// ses deux gestes par la spine, dans le hub du projet : commenter et suivre.

export type Personne = { id: number | null; name: string };

export type CommentaireDuRecording = {
  id: number;
  auteur: Personne | null;
  created_at: string;
  body_html: string | null;
  nature: "internal" | "reply" | "inbound";
  note_vocale: NoteVocale | null;
  // Ce que lit le menu ••• du commentaire (`CommentMenuFields`) ; absent d'une
  // réponse plus ancienne, le menu ne propose alors que « Copier le lien ».
  boosts?: { id: number; content: string; author: string | null; mine: boolean }[];
  can_boost?: boolean;
  can_edit?: boolean;
  can_trash?: boolean;
  bookmarked?: boolean;
  notified?: string[];
  // Le texte source avec ses pièces jointes ; nul quand une pièce n'est pas un fichier.
  source_html?: string | null;
};

// « Vu par » et « Pas encore vu » d'un message (`RecordingReaders`).
export type LecteursDuRecording = {
  vus: { id: number; name: string; first_seen_at: string }[];
  pas_vus: { id: number; name: string }[];
};

// Un endroit qui lie cet élément (« Référencé dans »), déjà filtré par le serveur sur
// les projets que la personne peut voir ; `id` est l'élément à ouvrir (la chose
// commentée quand c'est un commentaire qui cite).
export type ReferenceDuRecording = { id: number; titre: string; genre: string; projet: string };

export type FilDuRecording = {
  commentaires: CommentaireDuRecording[];
  commentaires_clos: boolean;
  boosts: { id: number; content: string; auteur: Personne | null; mine?: boolean }[];
  abonnes: Personne[];
  abonne: boolean;
  references?: ReferenceDuRecording[];
};

// Un geste sur le fil : la page (et l'onglet qui la liste) se rechargent.
// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que la page soit à jour.
function useGesteDuFil<V>(cles: readonly QueryKey[], appel: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () => Promise.all(cles.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useCommenterRecording(recordingId: number, cles: readonly QueryKey[]) {
  // `kind: "reply"` (sous un e-mail transféré) part aussi par e-mail à l'expéditeur.
  // `noteVocale` : le `signed_id` d'une note envoyée (envoi direct), qui peut tenir lieu de texte.
  return useGesteDuFil(cles, (c: { hubId: number; texte: string; kind?: "internal" | "reply"; noteVocale?: string | null }) =>
    api(`/recordings/${recordingId}/comments`, {
      method: "POST",
      body: { body: c.texte.trim() ? texteEnHtml(c.texte) : "", ...(c.kind ? { kind: c.kind } : {}), ...(c.noteVocale ? { voice_note: c.noteVocale } : {}) },
      hubId: c.hubId,
    }),
  );
}

export function useSuivreRecording(recordingId: number, cles: readonly QueryKey[]) {
  return useGesteDuFil(cles, (s: { hubId: number; suivre: boolean }) =>
    api(`/recordings/${recordingId}/subscription`, { method: s.suivre ? "POST" : "DELETE", hubId: s.hubId }),
  );
}

// Booster (un emoji ou quelques mots), retirer SON boost, clore ou rouvrir les
// commentaires : les gestes de la spine, dans le hub du projet.
export function useBoosterRecording(recordingId: number, cles: readonly QueryKey[]) {
  return useGesteDuFil(cles, (b: { hubId: number; content: string }) =>
    api(`/recordings/${recordingId}/boost`, { method: "POST", body: { content: b.content }, hubId: b.hubId }),
  );
}

export function useRetirerBoost(recordingId: number, cles: readonly QueryKey[]) {
  return useGesteDuFil(cles, (b: { hubId: number; boostId: number }) =>
    api(`/recordings/${recordingId}/boost`, { method: "DELETE", body: { boost_id: b.boostId }, hubId: b.hubId }),
  );
}

export function useClorreCommentaires(recordingId: number, cles: readonly QueryKey[]) {
  return useGesteDuFil(cles, (c: { hubId: number; clore: boolean }) =>
    api(`/recordings/${recordingId}/${c.clore ? "close_comments" : "reopen_comments"}`, { method: "POST", hubId: c.hubId }),
  );
}

const echapper = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");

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

// Archiver ou restaurer un recording par la spine, dans le hub du projet.
export function useArchiverRecording(recordingId: number, cles: readonly QueryKey[]) {
  return useGesteDuFil(cles, (a: { hubId: number; archiver: boolean }) =>
    api(`/recordings/${recordingId}/${a.archiver ? "archive" : "restore"}`, { method: "POST", hubId: a.hubId }),
  );
}

// La corbeille : la page n'existe plus ensuite. Sa requête est retirée (la
// relire répondrait 404) et seules les listes (`cles`) se rechargent.
export function useCorbeilleRecording(recordingId: number, page: QueryKey, cles: readonly QueryKey[]) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hubId: number) => api(`/recordings/${recordingId}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      client.removeQueries({ queryKey: page });
      return Promise.all(cles.map((queryKey) => client.invalidateQueries({ queryKey })));
    },
  });
}
