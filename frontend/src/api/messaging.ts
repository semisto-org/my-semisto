import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useSyncExternalStore } from "react";
import { api } from "./client";

// La Messagerie, dans un hub (app/controllers/api/v1/my_messaging_controller.rb) :
// GET /my/messaging (la colonne), GET /my/messaging/{channels|pings}/:id (le fil,
// `before` pour l'historique), POST …/messages (écrire), POST …/read (marquer lu).
// Sans `hubId`, le serveur prend le hub de la session, comme l'écran v1.

export type Venue = "canal" | "direct";
// `online` : la pastille verte de la v1, quand le serveur la donne.
export type Person = { id: number; name: string; online?: boolean };

// `favori` : la personne l'a mis dans ses favoris (en haut de la colonne).
export type ChannelRow = { location: "canal"; id: number; name: string; project_id: number; unread: number; mute: boolean; favorite?: boolean };
export type DirectRow = {
  location: "direct";
  id: number;
  name: string;
  group: boolean;
  participants: Person[];
  // L'image d'un groupe (96 px), ou rien.
  cover?: string | null;
  unread: number;
  mute: boolean;
  favorite?: boolean;
};
export type Row = ChannelRow | DirectRow;

export type TableOfContents = {
  hub: { id: number; name: string };
  unread: Row[];
  // Canaux et messages directs mis en favori par la personne.
  favorites: Row[];
  qg: { title: string; channels: ChannelRow[] } | null;
  sections: { key: string; title: string | null; color: string | null; channels: ChannelRow[] }[];
  directs: DirectRow[];
  // Les canaux des projets archivés (montrés pendant une recherche, ou ouverts).
  archives?: ChannelRow[];
  no_channel: boolean;
  no_direct_message: boolean;
  guards_to_process: number;
  unread_threads: number | null;
};

// Une réaction (un « boost » de la v1) : l'emoji, qui l'a posée, et si c'est la
// mienne (je peux la retirer).
export type Reaction = { id: number; content: string; author: Person; mine: boolean };
export type Quote = { id: number; author: string | null; excerpt: string };
export type Preview = { url: string; title: string | null; site: string; description: string | null; image: string | null };

// Un fichier joint, comme `shared/chat_file` : `url` (inline) et
// `telechargement` sont des adresses signées qui expirent (30 à 40 min) ; la
// relecture des 10 s en rend de fraîches.
export type FileItem = {
  id: number;
  name: string;
  type: string;
  size: number;
  kind: "image" | "pdf" | "video" | "audio" | "fichier";
  url: string;
  download: string;
};
export type VoiceNote = { url: string; type: string; size: number };

export type Message = {
  id: number;
  // Le texte (miroir du riche) : extraits, comparaisons. L'écran affiche corps_html.
  body: string;
  // Le corps rendu par le serveur comme en v1, HTML assaini : le seul HTML injecté.
  body_html: string | null;
  // Le HTML stocké, assaini, que l'éditeur recharge (seulement si on peut modifier).
  edit_body: string | null;
  author: Person | null;
  mine: boolean;
  created_at: string;
  replies: number;
  thread_of: string | null;
  root_thread_id: number | null;
  // Sous une racine de fil : les derniers répondants et l'heure de la dernière réponse.
  last_responders: Person[];
  last_answer_at: string | null;
  // Ma marque « Gardé de côté » à traiter sur ce message (pour moi seul).
  guard_id: number | null;
  files: FileItem[];
  voice_note: VoiceNote | null;
  boosts: Reaction[];
  reply_to: Quote | null;
  // Les droits viennent du serveur (les prédicats de la v1), jamais d'ici.
  editable: boolean;
  destroyable: boolean;
  previews: Preview[];
  preview_hideable: boolean;
};

export type Conversation = {
  location: Venue;
  id: number;
  name: string;
  project: { id: number; name: string } | null;
  archive: boolean;
  read_only: boolean;
  // Ma sourdine (#1447) sur cette conversation.
  mute: boolean;
  // Mon favori (2026-12-23) : la conversation est en haut de ma colonne.
  favorite?: boolean;
  participants?: Person[];
  // Un message direct : un groupe (nommé ou à plus de deux), et son nom posé.
  group?: boolean;
  group_name?: string;
  // Un canal : son nom seul, et ce que j'en peux faire (droits du serveur).
  channel_name?: string;
  renamable?: boolean;
  deletable?: boolean;
  // Un groupe : son image de couverture (96 px), ou rien.
  cover?: string | null;
};

export type Pane = { conversation: Conversation; messages: Message[]; older: boolean; boundary_id: number | null };

// Le temps réel de la v1 passe par des flux Turbo (du HTML) : l'app React relit
// toutes les 10 s, et TanStack Query s'arrête tout seul quand l'onglet est caché.
export const REFRESH = 10_000;

// Le temps réel (`RealTime.tsx`, Action Cable) : tant que la websocket est
// branchée et la Messagerie abonnée, plus de relevé périodique ; dès qu'elle
// tombe, le relevé repart, et il s'arrête à la reconnexion.
let inDirect = false;
const directListeners = new Set<() => void>();
export function setInDirect(v: boolean) {
  if (inDirect === v) return;
  inDirect = v;
  for (const f of directListeners) f();
}
export function useInDirect() {
  return useSyncExternalStore(
    (f) => {
      directListeners.add(f);
      return () => directListeners.delete(f);
    },
    () => inDirect,
    () => false,
  );
}
const statement = (direct: boolean) => (direct ? false : REFRESH);
// La colonne, même en direct, se relit lentement : un canal créé, renommé ou
// supprimé par quelqu'un d'autre ne produit aucun signal. TanStack Query ne
// relève pas un onglet caché (`refetchIntervalInBackground` reste faux).
export const COLUMN_IN_DIRECT = 60_000;

// « … écrit » : un signal au serveur, au plus une fois toutes les trois
// secondes par conversation (la cadence de la v1, que le serveur tient aussi).
const lastSignals = new Map<string, number>();
export function reportWriting(hubId: number | null, venue: Venue, id: number) {
  const key = `${hubId ?? "session"}-${venue}-${id}`;
  const currentNow = Date.now();
  if (currentNow - (lastSignals.get(key) ?? 0) < 3_000) return;
  lastSignals.set(key, currentNow);
  api(`${path(venue, id)}/typing`, { method: "POST", hubId }).catch(() => {});
}
export const messagingKey = (hubId: number | null) => base(hubId);

const path = (venue: Venue, id: number) => `/my/messaging/${venue === "canal" ? "channels" : "pings"}/${id}`;
const base = (hubId: number | null) => ["messagerie", hubId ?? "session"] as const;

export function useTableOfContents(hubId: number | null, enabled = true) {
  const direct = useInDirect();
  return useQuery<TableOfContents>({
    queryKey: [...base(hubId), "sommaire"],
    queryFn: ({ signal }) => api<{ messaging: TableOfContents }>("/my/messaging", { signal, hubId }).then((r) => r.messaging),
    refetchInterval: direct ? COLUMN_IN_DIRECT : REFRESH,
    placeholderData: (previous) => previous,
    enabled,
  });
}

// Le premier écran : les derniers messages, relus au signal du temps réel
// (ou toutes les 10 s quand la websocket est coupée).
export function useThread(hubId: number | null, venue: Venue, id: number) {
  const direct = useInDirect();
  return useQuery<Pane>({
    queryKey: [...base(hubId), "fil", venue, id],
    queryFn: ({ signal }) => api<Pane>(path(venue, id), { signal, hubId }),
    refetchInterval: statement(direct),
  });
}

// L'historique : la page juste avant `avant` (le plus ancien message déjà vu).
export function readFormer(hubId: number | null, venue: Venue, id: number, before: number) {
  return api<Pane>(`${path(venue, id)}?before=${before}`, { hubId });
}

export function useMarkRead(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { location: Venue; id: number }) => api(`${path(c.location, c.id)}/read`, { method: "POST", hubId }),
    onSettled: () => client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
  });
}

export function useWrite(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    // `html` : le HTML de l'éditeur, envoyé en `rich_body` comme le composer v1.
    // `fil` : répondre dans le fil de cette racine, et aussi dans le canal ou non.
    // `fichiers` et `note` : des `signed_id` de l'envoi direct (api/directUpload.ts).
    mutationFn: (c: {
      location: Venue;
      id: number;
      html: string;
      answerTo?: number | null;
      thread?: { root: number; aussiDansLeCanal: boolean };
      files?: string[];
      note?: string | null;
    }) =>
      api<{ message: Message }>(`${path(c.location, c.id)}/messages`, {
        method: "POST",
        hubId,
        body: {
          rich_body: c.html,
          ...(c.answerTo ? { reply_to_id: c.answerTo } : {}),
          ...(c.thread ? { thread_parent_id: c.thread.root, also_in_channel: c.thread.aussiDansLeCanal } : {}),
          ...(c.files && c.files.length > 0 ? { files: c.files } : {}),
          ...(c.note ? { voice_note: c.note } : {}),
        },
      }),
    // Rendre la promesse garde l'envoi « en cours » jusqu'au fil rechargé (le
    // panneau du fil se range sous la même clé que sa conversation).
    onSettled: (_r, _e, c) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", c.location, c.id] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "fils"] }),
      ]),
  });
}

// ── Les fils de discussion (#1444) ─────────────────────────────────────────
export type DiscussionThread = { conversation: Conversation; root: Message; replies: Message[]; tracked: boolean; concerned: boolean };

export function useDiscussionThread(hubId: number | null, venue: Venue, id: number, root: number) {
  const direct = useInDirect();
  return useQuery<DiscussionThread>({
    queryKey: [...base(hubId), "fil", venue, id, "discussion", root],
    queryFn: ({ signal }) => api<DiscussionThread>(`${path(venue, id)}/threads/${root}`, { signal, hubId }),
    refetchInterval: statement(direct),
  });
}

export function useReadThread(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { location: Venue; id: number; root: number }) => api(`${path(c.location, c.id)}/threads/${c.root}/read`, { method: "POST", hubId }),
    onSettled: () =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "fils"] }),
      ]),
  });
}

// « Ne plus suivre » / « Suivre le fil » : la porte /thread_unfollows d'avant la v2.
export function useFollowThread(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { location: Venue; id: number; root: number; suivre: boolean }) =>
      api("/thread_unfollows", {
        method: c.suivre ? "DELETE" : "POST",
        hubId,
        body: { kind: c.location === "canal" ? "campfire" : "ping", id: c.id, message_id: c.root },
      }),
    onSettled: (_r, _e, c) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", c.location, c.id, "discussion", c.root] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "fils"] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
      ]),
  });
}

export type FollowedThread = {
  location: Venue;
  conversation_id: number;
  name: string;
  root_id: number;
  author: Person | null;
  short_author: string | null;
  excerpt: string;
  replies: number;
  latest: string;
  unread: number;
};

export function useThreads(hubId: number | null) {
  const direct = useInDirect();
  return useQuery<FollowedThread[]>({
    queryKey: [...base(hubId), "fils"],
    queryFn: ({ signal }) => api<{ threads: FollowedThread[] }>("/my/messaging/threads", { signal, hubId }).then((r) => r.threads),
    refetchInterval: statement(direct),
  });
}

// ── « Gardés de côté » : la porte /my/saved_messages d'avant la v2 ──────────
export type Guard = {
  id: number;
  kind: "campfire" | "ping";
  message_id: number;
  channel_id: number | null;
  channel_name: string | null;
  thread_root_id: number | null;
  excerpt: string;
  author: string | null;
  message_created_at: string | null;
  completed: boolean;
  completed_at: string | null;
  personal_reminder_id: number | null;
};
export type GuardStatus = "open" | "completed";

export function useGuards(hubId: number | null, status: GuardStatus) {
  return useQuery<Guard[]>({
    queryKey: [...base(hubId), "gardes", status],
    queryFn: ({ signal }) => api<{ saved_messages: Guard[] }>(`/my/saved_messages?status=${status}`, { signal, hubId }).then((r) => r.saved_messages),
  });
}

export type GuardAction =
  | { what: "garder"; location: Venue; message: number }
  | { what: "retirer"; garde: number }
  | { what: "fait"; garde: number }
  | { what: "rouvrir"; garde: number }
  | { what: "tache"; garde: number };

export function useGuardAction(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GuardAction) => {
      switch (g.what) {
        case "garder":
          return api("/my/saved_messages", { method: "POST", hubId, body: { kind: g.location === "canal" ? "campfire" : "ping", message_id: g.message } });
        case "retirer":
          return api(`/my/saved_messages/${g.garde}`, { method: "DELETE", hubId });
        case "fait":
        case "rouvrir":
          return api(`/my/saved_messages/${g.garde}`, { method: "PATCH", hubId, body: { saved_message: { completed: g.what === "fait" } } });
        case "tache":
          return api(`/my/saved_messages/${g.garde}/task`, { method: "POST", hubId });
      }
    },
    // La marque se lit sur les messages, la colonne et la vue : tout se relit.
    onSettled: () => client.invalidateQueries({ queryKey: base(hubId) }),
  });
}

// Les gestes sur un message déjà parti passent par les portes d'avant la v2 :
// /recordings/:salon/lines/:id (salon) et /pings/:ping/messages/:id (direct).
export type Action =
  | { what: "modifier"; html: string }
  | { what: "supprimer" }
  | { what: "masquer" }
  // Une réaction (le « boost » de la v1) : poser un emoji, retirer la sienne.
  | { what: "reagir"; emoji: string }
  | { what: "retirer_reaction"; reaction: number };
export type Target = { location: Venue; conversation: number; message: number };

const messagePath = (c: Target) =>
  c.location === "canal" ? `/recordings/${c.conversation}/lines/${c.message}` : `/pings/${c.conversation}/messages/${c.message}`;

export function act(hubId: number | null, target: Target, action: Action): Promise<unknown> {
  const url = messagePath(target);
  switch (action.what) {
    case "modifier":
      return api(url, { method: "PATCH", hubId, body: { rich_body: action.html } });
    case "supprimer":
      return api(url, { method: "DELETE", hubId });
    case "masquer":
      return api(`${url}/preview`, { method: "DELETE", hubId });
    case "reagir":
      return api(`${url}/boost`, { method: "POST", hubId, body: { content: action.emoji } });
    case "retirer_reaction":
      return api(`${url}/boost`, { method: "DELETE", hubId, body: { boost_id: action.reaction } });
  }
}

export function useAction(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { target: Target; gesture: Action }) => act(hubId, v.target, v.gesture),
    // Rendre la promesse : le geste reste « en cours » jusqu'au fil rechargé.
    onSettled: (_r, _e, v) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", v.target.location, v.target.conversation] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
      ]),
  });
}

// Qui on peut citer dans cette conversation (la pièce du typeahead v1) :
// chargé au premier « @ », gardé le temps de la conversation.
export type Mentionable = {
  name: string;
  insert: string;
  searched: string;
  number: number | null;
  label: string | null;
  kind: "personne" | "groupe" | "canal";
};

// Who is in a channel: the human members of its project, by name, with their
// presence and the bearer flagged (`moi`).
export type ChannelMember = Person & { online: boolean; me: boolean };
export function useChannelMembers(hubId: number | null, id: number, enabled = true) {
  return useQuery<ChannelMember[]>({
    queryKey: [...base(hubId), "membres", id],
    queryFn: ({ signal }) => api<{ members: ChannelMember[] }>(`${path("canal", id)}/members`, { signal, hubId }).then((r) => r.members),
    staleTime: 60_000,
    enabled,
  });
}

export function useMentionables(hubId: number | null, venue: Venue, id: number, enabled: boolean) {
  return useQuery<Mentionable[]>({
    queryKey: [...base(hubId), "mentionnables", venue, id],
    queryFn: ({ signal }) => api<{ mentionables: Mentionable[] }>(`${path(venue, id)}/mentionables`, { signal, hubId }).then((r) => r.mentionables),
    staleTime: 5 * 60_000,
    enabled,
  });
}

// ── Gérer ses conversations ────────────────────────────────────────────────
// Les personnes à qui écrire (`User.pingable_by`, comme le sélecteur v1), ouvrir
// un message direct (la conversation existante se rouvre), le renommer, y
// ajouter quelqu'un, le quitter, la sourdine, la présence « en ligne ».

// La liste est plafonnée au serveur (200) : la recherche part donc au serveur
// (`q`, accents et casse ignorés), pour qu'un admin d'un grand hub trouve
// tout le monde. Pendant la frappe, la liste précédente reste affichée.
export function usePeople(hubId: number | null, q: string, enabled: boolean) {
  const reason = q.trim();
  return useQuery<Person[]>({
    queryKey: [...base(hubId), "personnes", reason],
    queryFn: ({ signal }) =>
      api<{ people: Person[] }>(`/my/messaging/people${reason ? `?q=${encodeURIComponent(reason)}` : ""}`, { signal, hubId }).then((r) => r.people),
    enabled,
    staleTime: 60_000,
    placeholderData: (previous) => previous,
  });
}

const tableOfContentsAndThread = (client: ReturnType<typeof useQueryClient>, hubId: number | null, venue?: Venue, id?: number) =>
  Promise.all([
    client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
    venue && id ? client.invalidateQueries({ queryKey: [...base(hubId), "fil", venue, id] }) : Promise.resolve(),
  ]);

export function useOpenDirect(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { people: number[]; name?: string }) =>
      api<{ conversation: { location: "direct"; id: number } }>("/my/messaging/pings", {
        method: "POST",
        hubId,
        body: { user_ids: c.people, ...(c.name ? { name: c.name } : {}) },
      }).then((r) => r.conversation),
    onSuccess: () => tableOfContentsAndThread(client, hubId),
  });
}

// Renommer, ajouter, quitter passent par les portes API de la v1 (`/pings/:id/…`).
export type DirectAction = { what: "renommer"; name: string } | { what: "ajouter"; person: number } | { what: "quitter" };

export function useManageDirect(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: DirectAction) =>
      g.what === "renommer"
        ? api(`/pings/${id}/name`, { method: "PATCH", hubId, body: { name: g.name } })
        : g.what === "ajouter"
          ? api(`/pings/${id}/members`, { method: "POST", hubId, body: { user_id: g.person } })
          : api(`/pings/${id}/membership`, { method: "DELETE", hubId }),
    onSuccess: (_r, g) =>
      g.what === "quitter"
        ? client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }).then(() => client.removeQueries({ queryKey: [...base(hubId), "fil", "direct", id] }))
        : tableOfContentsAndThread(client, hubId, "direct", id),
  });
}

// Archiver un message direct (`PingsController#archive`) : pour tout le monde,
// sans retour. La conversation quitte la colonne de chacun.
export function useArchiveDirect(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/pings/${id}/archive`, { method: "POST", hubId }),
    onSuccess: () => client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }).then(() => client.removeQueries({ queryKey: [...base(hubId), "fil", "direct", id] })),
  });
}

// L'image de couverture d'un groupe : un `signed_id` d'envoi direct la pose
// ou la remplace ; `null` la retire.
export function useCover(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (signedId: string | null) =>
      signedId ? api(`/pings/${id}/cover`, { method: "PATCH", hubId, body: { cover: signedId } }) : api(`/pings/${id}/cover`, { method: "DELETE", hubId }),
    onSuccess: () => tableOfContentsAndThread(client, hubId, "direct", id),
  });
}

// « Voir tous les fichiers » d'un message direct (`pings/files`).
export type ConversationFile = FileItem & {
  created_at: string;
  message_id: number;
  root_thread_id: number | null;
  in_flow: boolean;
  author: { id: number; name: string } | null;
};
export function useDirectFiles(hubId: number | null, id: number) {
  return useQuery<{ conversation: Conversation; files: ConversationFile[] }>({
    queryKey: [...base(hubId), "fichiers", "direct", id],
    queryFn: ({ signal }) => api(`/my/messaging/pings/${id}/files`, { signal, hubId }),
  });
}

export function useMute(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { location: Venue; id: number; muted: boolean }) => api(`${path(c.location, c.id)}/mute`, { method: c.muted ? "POST" : "DELETE", hubId }),
    onSuccess: (_r, c) => tableOfContentsAndThread(client, hubId, c.location, c.id),
  });
}

// Mes favoris (2026-12-23) : POST pour ajouter, DELETE pour retirer.
export function useFavorite(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { location: Venue; id: number; favorite: boolean }) => api(`${path(c.location, c.id)}/favorite`, { method: c.favorite ? "POST" : "DELETE", hubId }),
    onSuccess: (_r, c) => tableOfContentsAndThread(client, hubId, c.location, c.id),
  });
}

// Créer un canal : les projets dont je suis membre (`MessagingChannelsController`).
export type ProjectForChannel = { id: number; name: string };
export function useProjectsForChannel(hubId: number | null, enabled: boolean) {
  return useQuery<{ offered: boolean; projects: ProjectForChannel[] }>({
    queryKey: [...base(hubId), "projets-pour-canal"],
    queryFn: ({ signal }) => api("/my/messaging/channel_projects", { signal, hubId }),
    enabled,
    staleTime: 60_000,
  });
}

export function useCreateChannel(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { project: number; name: string }) =>
      api<{ conversation: { location: "canal"; id: number } }>("/my/messaging/channels", { method: "POST", hubId, body: { project_id: c.project, name: c.name } }).then(
        (r) => r.conversation,
      ),
    onSuccess: () => tableOfContentsAndThread(client, hubId),
  });
}

export type ChannelAction = { what: "renommer"; name: string } | { what: "supprimer" };
export function useManageChannel(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: ChannelAction) =>
      g.what === "renommer"
        ? api(`/my/messaging/channels/${id}/name`, { method: "PATCH", hubId, body: { name: g.name } })
        : api(`/my/messaging/channels/${id}`, { method: "DELETE", hubId }),
    onSuccess: (_r, g) =>
      g.what === "supprimer"
        ? client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }).then(() => client.removeQueries({ queryKey: [...base(hubId), "fil", "canal", id] }))
        : tableOfContentsAndThread(client, hubId, "canal", id),
  });
}

// Chercher dans une conversation (`MessagerieController#recherche`).
// `extrait` : la fenêtre du message centrée sur le premier mot trouvé
// (`MessagingHub::Excerpt`, comme la v1) ; `mots` : ce que l'écran y surligne.
export type Result = {
  id: number;
  excerpt: string;
  created_at: string;
  root_thread_id: number | null;
  // Une racine, ou une réponse envoyée aussi dans le canal : elle s'ouvre dans le canal.
  in_flow: boolean;
  author: { id: number; name: string } | null;
};
export type Search = { authors: { id: number; name: string }[]; words: string[]; results: Result[]; cap: boolean };
export function useSearch(hubId: number | null, venue: Venue, id: number, q: string, de: number | null) {
  const words = q.trim();
  return useQuery<Search>({
    queryKey: [...base(hubId), "recherche", venue, id, words, de],
    queryFn: ({ signal }) => {
      const p = new URLSearchParams();
      if (words) p.set("q", words);
      if (de) p.set("author", String(de));
      const qs = p.toString();
      return api(`${path(venue, id)}/search${qs ? `?${qs}` : ""}`, { signal, hubId });
    },
    placeholderData: (previous) => previous,
  });
}

// Le battement d'un écran visible (`presence_controller.js` en v1) : toutes les
// minutes tant que l'onglet est visible (TanStack Query s'arrête quand il est
// caché), il dit lesquelles des personnes affichées sont en ligne.
export const BEAT = 60_000;
export function usePresence(hubId: number | null, ids: number[]) {
  const key = [...new Set(ids)].sort((a, b) => a - b);
  return useQuery<Set<number>>({
    queryKey: [...base(hubId), "presence", key.join(",")],
    queryFn: ({ signal }) =>
      api<{ online: number[] }>("/my/messaging/presence", { method: "POST", hubId, signal, body: { ids: key } }).then((r) => new Set(r.online)),
    enabled: key.length > 0,
    refetchInterval: BEAT,
    placeholderData: (previous) => previous,
  });
}
