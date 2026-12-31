import { useMutation, useQueryClient, type QueryKey } from "@tanstack/react-query";
import type { VoiceNote } from "./messaging";
import { api } from "./client";

// Le fil d'un recording (commentaires, abonnés), tel que le rendent les pages
// v2 d'un message et d'un document (app/models/recording_thread.rb), et ses
// gestes par la spine, dans le hub du projet : commenter, suivre.

export type Person = { id: number | null; name: string };

export type RecordingComment = {
  id: number;
  author: Person | null;
  created_at: string;
  body_html: string | null;
  nature: "internal" | "reply" | "inbound";
  voice_note: VoiceNote | null;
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
export type RecordingReaders = {
  seen: { id: number; name: string; first_seen_at: string }[];
  not_seen: { id: number; name: string }[];
};

// Un endroit qui lie cet élément (« Référencé dans »), déjà filtré par le serveur sur
// les projets que la personne peut voir ; `id` est l'élément à ouvrir (la chose
// commentée quand c'est un commentaire qui cite).
export type RecordingReference = { id: number; title: string; kind: string; project: string };

export type RecordingThread = {
  comments: RecordingComment[];
  boosts: { id: number; content: string; author: Person | null; mine?: boolean }[];
  subscribers: Person[];
  subscriber: boolean;
  references?: RecordingReference[];
};

// Un geste sur le fil : la page (et l'onglet qui la liste) se rechargent.
// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que la page soit à jour.
function useThreadAction<V>(keys: readonly QueryKey[], call: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => Promise.all(keys.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useCommentRecording(recordingId: number, keys: readonly QueryKey[]) {
  // `html` is the shared rich editor output. `kind: "reply"` also emails the
  // sender of a forwarded message. `voiceNote` is a direct-upload signed_id
  // and can stand in for text.
  return useThreadAction(keys, (c: { hubId: number; html: string; kind?: "internal" | "reply"; noteVocale?: string | null }) =>
    api(`/recordings/${recordingId}/comments`, {
      method: "POST",
      body: { body: c.html, ...(c.kind ? { kind: c.kind } : {}), ...(c.noteVocale ? { voice_note: c.noteVocale } : {}) },
      hubId: c.hubId,
    }),
  );
}

export function useFollowRecording(recordingId: number, keys: readonly QueryKey[]) {
  return useThreadAction(keys, (s: { hubId: number; suivre: boolean }) =>
    api(`/recordings/${recordingId}/subscription`, { method: s.suivre ? "POST" : "DELETE", hubId: s.hubId }),
  );
}

const escape = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");

// Les adresses web deviennent des liens ; la ponctuation qui les suit reste du texte.
function link(row: string) {
  return row
    .split(/(https?:\/\/[^\s<>"']+)/g)
    .map((chunk, i) => {
      if (i % 2 === 0) return escape(chunk);
      const remainder = chunk.match(/[.,;:!?)\]]+$/)?.[0] ?? "";
      const url = remainder ? chunk.slice(0, -remainder.length) : chunk;
      return `<a href="${escape(url)}">${escape(url)}</a>${escape(remainder)}`;
    })
    .join("");
}

// Le texte du champ, en HTML minimal : un paragraphe par bloc séparé d'une
// ligne vide, un retour à la ligne dans un bloc, des liens pour les adresses.
// Tout le reste est échappé ; le serveur assainit de toute façon au rendu.
export function textInHtml(text: string): string {
  return text
    .replace(/\r\n?/g, "\n")
    .trim()
    .split(/\n\s*\n/)
    .map((block) => `<p>${block.split("\n").map(link).join("<br>")}</p>`)
    .join("");
}

// Archiver ou restaurer un recording par la spine, dans le hub du projet.
export function useArchiveRecording(recordingId: number, keys: readonly QueryKey[]) {
  return useThreadAction(keys, (a: { hubId: number; archiver: boolean }) =>
    api(`/recordings/${recordingId}/${a.archiver ? "archive" : "restore"}`, { method: "POST", hubId: a.hubId }),
  );
}

// La corbeille : la page n'existe plus ensuite. Sa requête est retirée (la
// relire répondrait 404) et seules les listes (`cles`) se rechargent.
export function useRecordingTrash(recordingId: number, page: QueryKey, keys: readonly QueryKey[]) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hubId: number) => api(`/recordings/${recordingId}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      client.removeQueries({ queryKey: page });
      return Promise.all(keys.map((queryKey) => client.invalidateQueries({ queryKey })));
    },
  });
}
