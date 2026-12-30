import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useSyncExternalStore } from "react";
import { api } from "./client";

// La Messagerie, dans un hub (app/controllers/api/v1/my_messaging_controller.rb) :
// GET /my/messaging (la colonne), GET /my/messaging/{channels|pings}/:id (le fil,
// `before` pour l'historique), POST …/messages (écrire), POST …/read (marquer lu).
// Sans `hubId`, le serveur prend le hub de la session, comme l'écran v1.

export type Lieu = "canal" | "direct";
// `en_ligne` : la pastille verte de la v1, quand le serveur la donne.
export type Personne = { id: number; name: string; en_ligne?: boolean };

// `favori` : la personne l'a mis dans ses favoris (en haut de la colonne).
export type LigneCanal = { lieu: "canal"; id: number; nom: string; projet_id: number; non_lus: number; sourdine: boolean; favori?: boolean };
export type LigneDirect = {
  lieu: "direct";
  id: number;
  nom: string;
  groupe: boolean;
  participants: Personne[];
  // L'image d'un groupe (96 px), ou rien.
  couverture?: string | null;
  non_lus: number;
  sourdine: boolean;
  favori?: boolean;
};
export type Ligne = LigneCanal | LigneDirect;

export type Sommaire = {
  hub: { id: number; name: string };
  non_lus: Ligne[];
  // Canaux et messages directs mis en favori par la personne.
  favoris: Ligne[];
  qg: { titre: string; canaux: LigneCanal[] } | null;
  sections: { cle: string; titre: string | null; couleur: string | null; canaux: LigneCanal[] }[];
  directs: LigneDirect[];
  // Les canaux des projets archivés (montrés pendant une recherche, ou ouverts).
  archives?: LigneCanal[];
  aucun_canal: boolean;
  aucun_direct: boolean;
  gardes_a_traiter: number;
  fils_non_lus: number | null;
};

// Une réaction (un « boost » de la v1) : l'emoji, qui l'a posée, et si c'est la
// mienne (je peux la retirer).
export type Reaction = { id: number; contenu: string; auteur: Personne; mien: boolean };
export type Citation = { id: number; auteur: string | null; extrait: string };
export type Apercu = { url: string; titre: string | null; site: string; description: string | null; image: string | null };

// Un fichier joint, comme `shared/chat_file` : `url` (inline) et
// `telechargement` sont des adresses signées qui expirent (30 à 40 min) ; la
// relecture des 10 s en rend de fraîches.
export type Fichier = {
  id: number;
  nom: string;
  type: string;
  taille: number;
  genre: "image" | "pdf" | "video" | "audio" | "fichier";
  url: string;
  telechargement: string;
};
export type NoteVocale = { url: string; type: string; taille: number };

export type Message = {
  id: number;
  // Le texte (miroir du riche) : extraits, comparaisons. L'écran affiche corps_html.
  corps: string;
  // Le corps rendu par le serveur comme en v1, HTML assaini : le seul HTML injecté.
  corps_html: string | null;
  // Le HTML stocké, assaini, que l'éditeur recharge (seulement si on peut modifier).
  corps_edition: string | null;
  auteur: Personne | null;
  mien: boolean;
  created_at: string;
  reponses: number;
  fil_de: string | null;
  fil_racine_id: number | null;
  // Sous une racine de fil : les derniers répondants et l'heure de la dernière réponse.
  derniers_repondants: Personne[];
  derniere_reponse_at: string | null;
  // Ma marque « Gardé de côté » à traiter sur ce message (pour moi seul).
  garde_id: number | null;
  fichiers: Fichier[];
  note_vocale: NoteVocale | null;
  boosts: Reaction[];
  reponse_a: Citation | null;
  // Les droits viennent du serveur (les prédicats de la v1), jamais d'ici.
  editable: boolean;
  destroyable: boolean;
  apercus: Apercu[];
  apercu_masquable: boolean;
};

export type Conversation = {
  lieu: Lieu;
  id: number;
  nom: string;
  projet: { id: number; name: string } | null;
  archive: boolean;
  lecture_seule: boolean;
  // Ma sourdine (#1447) sur cette conversation.
  sourdine: boolean;
  // Mon favori (2026-12-23) : la conversation est en haut de ma colonne.
  favori?: boolean;
  participants?: Personne[];
  // Un message direct : un groupe (nommé ou à plus de deux), et son nom posé.
  groupe?: boolean;
  nom_du_groupe?: string;
  // Un canal : son nom seul, et ce que j'en peux faire (droits du serveur).
  nom_du_canal?: string;
  renommable?: boolean;
  supprimable?: boolean;
  // Un groupe : son image de couverture (96 px), ou rien.
  couverture?: string | null;
};

export type Fenetre = { conversation: Conversation; messages: Message[]; plus_anciens: boolean; frontiere_id: number | null };

// Le temps réel de la v1 passe par des flux Turbo (du HTML) : l'app React relit
// toutes les 10 s, et TanStack Query s'arrête tout seul quand l'onglet est caché.
export const RAFRAICHIR = 10_000;

// Le temps réel (`TempsReel.tsx`, Action Cable) : tant que la websocket est
// branchée et la Messagerie abonnée, plus de relevé périodique ; dès qu'elle
// tombe, le relevé repart, et il s'arrête à la reconnexion.
let enDirect = false;
const ecouteursDirect = new Set<() => void>();
export function poserEnDirect(v: boolean) {
  if (enDirect === v) return;
  enDirect = v;
  for (const f of ecouteursDirect) f();
}
export function useEnDirect() {
  return useSyncExternalStore(
    (f) => {
      ecouteursDirect.add(f);
      return () => ecouteursDirect.delete(f);
    },
    () => enDirect,
    () => false,
  );
}
const releve = (direct: boolean) => (direct ? false : RAFRAICHIR);
// La colonne, même en direct, se relit lentement : un canal créé, renommé ou
// supprimé par quelqu'un d'autre ne produit aucun signal. TanStack Query ne
// relève pas un onglet caché (`refetchIntervalInBackground` reste faux).
export const COLONNE_EN_DIRECT = 60_000;

// « … écrit » : un signal au serveur, au plus une fois toutes les trois
// secondes par conversation (la cadence de la v1, que le serveur tient aussi).
const derniersSignaux = new Map<string, number>();
export function signalerEcriture(hubId: number | null, lieu: Lieu, id: number) {
  const cle = `${hubId ?? "session"}-${lieu}-${id}`;
  const maintenant = Date.now();
  if (maintenant - (derniersSignaux.get(cle) ?? 0) < 3_000) return;
  derniersSignaux.set(cle, maintenant);
  api(`${chemin(lieu, id)}/typing`, { method: "POST", hubId }).catch(() => {});
}
export const cleMessagerie = (hubId: number | null) => base(hubId);

const chemin = (lieu: Lieu, id: number) => `/my/messaging/${lieu === "canal" ? "channels" : "pings"}/${id}`;
const base = (hubId: number | null) => ["messagerie", hubId ?? "session"] as const;

export function useSommaire(hubId: number | null, enabled = true) {
  const direct = useEnDirect();
  return useQuery<Sommaire>({
    queryKey: [...base(hubId), "sommaire"],
    queryFn: ({ signal }) => api<{ messagerie: Sommaire }>("/my/messaging", { signal, hubId }).then((r) => r.messagerie),
    refetchInterval: direct ? COLONNE_EN_DIRECT : RAFRAICHIR,
    placeholderData: (precedent) => precedent,
    enabled,
  });
}

// Le premier écran : les derniers messages, relus au signal du temps réel
// (ou toutes les 10 s quand la websocket est coupée).
export function useFil(hubId: number | null, lieu: Lieu, id: number) {
  const direct = useEnDirect();
  return useQuery<Fenetre>({
    queryKey: [...base(hubId), "fil", lieu, id],
    queryFn: ({ signal }) => api<Fenetre>(chemin(lieu, id), { signal, hubId }),
    refetchInterval: releve(direct),
  });
}

// L'historique : la page juste avant `avant` (le plus ancien message déjà vu).
export function lireAnciens(hubId: number | null, lieu: Lieu, id: number, avant: number) {
  return api<Fenetre>(`${chemin(lieu, id)}?before=${avant}`, { hubId });
}

export function useMarquerLu(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { lieu: Lieu; id: number }) => api(`${chemin(c.lieu, c.id)}/read`, { method: "POST", hubId }),
    onSettled: () => client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
  });
}

export function useEcrire(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    // `html` : le HTML de l'éditeur, envoyé en `rich_body` comme le composer v1.
    // `fil` : répondre dans le fil de cette racine, et aussi dans le canal ou non.
    // `fichiers` et `note` : des `signed_id` de l'envoi direct (api/envoiDirect.ts).
    mutationFn: (c: {
      lieu: Lieu;
      id: number;
      html: string;
      reponseA?: number | null;
      fil?: { racine: number; aussiDansLeCanal: boolean };
      fichiers?: string[];
      note?: string | null;
    }) =>
      api<{ message: Message }>(`${chemin(c.lieu, c.id)}/messages`, {
        method: "POST",
        hubId,
        body: {
          rich_body: c.html,
          ...(c.reponseA ? { reply_to_id: c.reponseA } : {}),
          ...(c.fil ? { thread_parent_id: c.fil.racine, also_in_channel: c.fil.aussiDansLeCanal } : {}),
          ...(c.fichiers && c.fichiers.length > 0 ? { files: c.fichiers } : {}),
          ...(c.note ? { voice_note: c.note } : {}),
        },
      }),
    // Rendre la promesse garde l'envoi « en cours » jusqu'au fil rechargé (le
    // panneau du fil se range sous la même clé que sa conversation).
    onSettled: (_r, _e, c) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", c.lieu, c.id] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "fils"] }),
      ]),
  });
}

// ── Les fils de discussion (#1444) ─────────────────────────────────────────
export type FilDeDiscussion = { conversation: Conversation; racine: Message; reponses: Message[]; suivi: boolean; concerne: boolean };

export function useFilDeDiscussion(hubId: number | null, lieu: Lieu, id: number, racine: number) {
  const direct = useEnDirect();
  return useQuery<FilDeDiscussion>({
    queryKey: [...base(hubId), "fil", lieu, id, "discussion", racine],
    queryFn: ({ signal }) => api<FilDeDiscussion>(`${chemin(lieu, id)}/threads/${racine}`, { signal, hubId }),
    refetchInterval: releve(direct),
  });
}

export function useLireFil(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { lieu: Lieu; id: number; racine: number }) => api(`${chemin(c.lieu, c.id)}/threads/${c.racine}/read`, { method: "POST", hubId }),
    onSettled: () =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "fils"] }),
      ]),
  });
}

// « Ne plus suivre » / « Suivre le fil » : la porte /thread_unfollows d'avant la v2.
export function useSuivreFil(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { lieu: Lieu; id: number; racine: number; suivre: boolean }) =>
      api("/thread_unfollows", {
        method: c.suivre ? "DELETE" : "POST",
        hubId,
        body: { kind: c.lieu === "canal" ? "campfire" : "ping", id: c.id, message_id: c.racine },
      }),
    onSettled: (_r, _e, c) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", c.lieu, c.id, "discussion", c.racine] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "fils"] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
      ]),
  });
}

export type FilSuivi = {
  lieu: Lieu;
  conversation_id: number;
  nom: string;
  racine_id: number;
  auteur: Personne | null;
  auteur_court: string | null;
  extrait: string;
  reponses: number;
  derniere: string;
  non_lus: number;
};

export function useFils(hubId: number | null) {
  const direct = useEnDirect();
  return useQuery<FilSuivi[]>({
    queryKey: [...base(hubId), "fils"],
    queryFn: ({ signal }) => api<{ fils: FilSuivi[] }>("/my/messaging/threads", { signal, hubId }).then((r) => r.fils),
    refetchInterval: releve(direct),
  });
}

// ── « Gardés de côté » : la porte /my/saved_messages d'avant la v2 ──────────
export type Garde = {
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
export type StatutGardes = "open" | "completed";

export function useGardes(hubId: number | null, statut: StatutGardes) {
  return useQuery<Garde[]>({
    queryKey: [...base(hubId), "gardes", statut],
    queryFn: ({ signal }) => api<{ saved_messages: Garde[] }>(`/my/saved_messages?status=${statut}`, { signal, hubId }).then((r) => r.saved_messages),
  });
}

export type GesteGarde =
  | { quoi: "garder"; lieu: Lieu; message: number }
  | { quoi: "retirer"; garde: number }
  | { quoi: "fait"; garde: number }
  | { quoi: "rouvrir"; garde: number }
  | { quoi: "tache"; garde: number };

export function useGesteGarde(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteGarde) => {
      switch (g.quoi) {
        case "garder":
          return api("/my/saved_messages", { method: "POST", hubId, body: { kind: g.lieu === "canal" ? "campfire" : "ping", message_id: g.message } });
        case "retirer":
          return api(`/my/saved_messages/${g.garde}`, { method: "DELETE", hubId });
        case "fait":
        case "rouvrir":
          return api(`/my/saved_messages/${g.garde}`, { method: "PATCH", hubId, body: { saved_message: { completed: g.quoi === "fait" } } });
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
export type Geste =
  | { quoi: "modifier"; html: string }
  | { quoi: "supprimer" }
  | { quoi: "masquer" }
  // Une réaction (le « boost » de la v1) : poser un emoji, retirer la sienne.
  | { quoi: "reagir"; emoji: string }
  | { quoi: "retirer_reaction"; reaction: number };
export type Cible = { lieu: Lieu; conversation: number; message: number };

const cheminMessage = (c: Cible) =>
  c.lieu === "canal" ? `/recordings/${c.conversation}/lines/${c.message}` : `/pings/${c.conversation}/messages/${c.message}`;

export function agir(hubId: number | null, cible: Cible, geste: Geste): Promise<unknown> {
  const url = cheminMessage(cible);
  switch (geste.quoi) {
    case "modifier":
      return api(url, { method: "PATCH", hubId, body: { rich_body: geste.html } });
    case "supprimer":
      return api(url, { method: "DELETE", hubId });
    case "masquer":
      return api(`${url}/preview`, { method: "DELETE", hubId });
    case "reagir":
      return api(`${url}/boost`, { method: "POST", hubId, body: { content: geste.emoji } });
    case "retirer_reaction":
      return api(`${url}/boost`, { method: "DELETE", hubId, body: { boost_id: geste.reaction } });
  }
}

export function useGeste(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { cible: Cible; geste: Geste }) => agir(hubId, v.cible, v.geste),
    // Rendre la promesse : le geste reste « en cours » jusqu'au fil rechargé.
    onSettled: (_r, _e, v) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", v.cible.lieu, v.cible.conversation] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
      ]),
  });
}

// Qui on peut citer dans cette conversation (la pièce du typeahead v1) :
// chargé au premier « @ », gardé le temps de la conversation.
export type Mentionnable = {
  nom: string;
  inserer: string;
  cherche: string;
  nombre: number | null;
  etiquette: string | null;
  genre: "personne" | "groupe" | "canal";
};

// Who is in a channel: the human members of its project, by name, with their
// presence and the bearer flagged (`moi`).
export type MembreDuCanal = Personne & { en_ligne: boolean; moi: boolean };
export function useMembresDuCanal(hubId: number | null, id: number, enabled = true) {
  return useQuery<MembreDuCanal[]>({
    queryKey: [...base(hubId), "membres", id],
    queryFn: ({ signal }) => api<{ membres: MembreDuCanal[] }>(`${chemin("canal", id)}/members`, { signal, hubId }).then((r) => r.membres),
    staleTime: 60_000,
    enabled,
  });
}

export function useMentionnables(hubId: number | null, lieu: Lieu, id: number, enabled: boolean) {
  return useQuery<Mentionnable[]>({
    queryKey: [...base(hubId), "mentionnables", lieu, id],
    queryFn: ({ signal }) => api<{ mentionnables: Mentionnable[] }>(`${chemin(lieu, id)}/mentionables`, { signal, hubId }).then((r) => r.mentionnables),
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
export function usePersonnes(hubId: number | null, q: string, enabled: boolean) {
  const motif = q.trim();
  return useQuery<Personne[]>({
    queryKey: [...base(hubId), "personnes", motif],
    queryFn: ({ signal }) =>
      api<{ personnes: Personne[] }>(`/my/messaging/people${motif ? `?q=${encodeURIComponent(motif)}` : ""}`, { signal, hubId }).then((r) => r.personnes),
    enabled,
    staleTime: 60_000,
    placeholderData: (precedent) => precedent,
  });
}

const sommaireEtFil = (client: ReturnType<typeof useQueryClient>, hubId: number | null, lieu?: Lieu, id?: number) =>
  Promise.all([
    client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
    lieu && id ? client.invalidateQueries({ queryKey: [...base(hubId), "fil", lieu, id] }) : Promise.resolve(),
  ]);

export function useOuvrirDirect(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { personnes: number[]; nom?: string }) =>
      api<{ conversation: { lieu: "direct"; id: number } }>("/my/messaging/pings", {
        method: "POST",
        hubId,
        body: { user_ids: c.personnes, ...(c.nom ? { name: c.nom } : {}) },
      }).then((r) => r.conversation),
    onSuccess: () => sommaireEtFil(client, hubId),
  });
}

// Renommer, ajouter, quitter passent par les portes API de la v1 (`/pings/:id/…`).
export type GesteDirect = { quoi: "renommer"; nom: string } | { quoi: "ajouter"; personne: number } | { quoi: "quitter" };

export function useGererDirect(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteDirect) =>
      g.quoi === "renommer"
        ? api(`/pings/${id}/name`, { method: "PATCH", hubId, body: { name: g.nom } })
        : g.quoi === "ajouter"
          ? api(`/pings/${id}/members`, { method: "POST", hubId, body: { user_id: g.personne } })
          : api(`/pings/${id}/membership`, { method: "DELETE", hubId }),
    onSuccess: (_r, g) =>
      g.quoi === "quitter"
        ? client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }).then(() => client.removeQueries({ queryKey: [...base(hubId), "fil", "direct", id] }))
        : sommaireEtFil(client, hubId, "direct", id),
  });
}

// Archiver un message direct (`PingsController#archive`) : pour tout le monde,
// sans retour. La conversation quitte la colonne de chacun.
export function useArchiverDirect(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/pings/${id}/archive`, { method: "POST", hubId }),
    onSuccess: () => client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }).then(() => client.removeQueries({ queryKey: [...base(hubId), "fil", "direct", id] })),
  });
}

// L'image de couverture d'un groupe : un `signed_id` d'envoi direct la pose
// ou la remplace ; `null` la retire.
export function useCouverture(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (signedId: string | null) =>
      signedId ? api(`/pings/${id}/cover`, { method: "PATCH", hubId, body: { cover: signedId } }) : api(`/pings/${id}/cover`, { method: "DELETE", hubId }),
    onSuccess: () => sommaireEtFil(client, hubId, "direct", id),
  });
}

// « Voir tous les fichiers » d'un message direct (`pings/files`).
export type FichierDeConversation = Fichier & {
  created_at: string;
  message_id: number;
  fil_racine_id: number | null;
  dans_le_flux: boolean;
  auteur: { id: number; name: string } | null;
};
export function useFichiersDirect(hubId: number | null, id: number) {
  return useQuery<{ conversation: Conversation; fichiers: FichierDeConversation[] }>({
    queryKey: [...base(hubId), "fichiers", "direct", id],
    queryFn: ({ signal }) => api(`/my/messaging/pings/${id}/files`, { signal, hubId }),
  });
}

export function useSourdine(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { lieu: Lieu; id: number; muet: boolean }) => api(`${chemin(c.lieu, c.id)}/mute`, { method: c.muet ? "POST" : "DELETE", hubId }),
    onSuccess: (_r, c) => sommaireEtFil(client, hubId, c.lieu, c.id),
  });
}

// Mes favoris (2026-12-23) : POST pour ajouter, DELETE pour retirer.
export function useFavori(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { lieu: Lieu; id: number; favori: boolean }) => api(`${chemin(c.lieu, c.id)}/favorite`, { method: c.favori ? "POST" : "DELETE", hubId }),
    onSuccess: (_r, c) => sommaireEtFil(client, hubId, c.lieu, c.id),
  });
}

// Créer un canal : les projets dont je suis membre (`MessagingChannelsController`).
export type ProjetPourCanal = { id: number; name: string };
export function useProjetsPourCanal(hubId: number | null, enabled: boolean) {
  return useQuery<{ offert: boolean; projets: ProjetPourCanal[] }>({
    queryKey: [...base(hubId), "projets-pour-canal"],
    queryFn: ({ signal }) => api("/my/messaging/channel_projects", { signal, hubId }),
    enabled,
    staleTime: 60_000,
  });
}

export function useCreerCanal(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { projet: number; nom: string }) =>
      api<{ conversation: { lieu: "canal"; id: number } }>("/my/messaging/channels", { method: "POST", hubId, body: { project_id: c.projet, name: c.nom } }).then(
        (r) => r.conversation,
      ),
    onSuccess: () => sommaireEtFil(client, hubId),
  });
}

export type GesteCanal = { quoi: "renommer"; nom: string } | { quoi: "supprimer" };
export function useGererCanal(hubId: number | null, id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteCanal) =>
      g.quoi === "renommer"
        ? api(`/my/messaging/channels/${id}/name`, { method: "PATCH", hubId, body: { name: g.nom } })
        : api(`/my/messaging/channels/${id}`, { method: "DELETE", hubId }),
    onSuccess: (_r, g) =>
      g.quoi === "supprimer"
        ? client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }).then(() => client.removeQueries({ queryKey: [...base(hubId), "fil", "canal", id] }))
        : sommaireEtFil(client, hubId, "canal", id),
  });
}

// Chercher dans une conversation (`MessagerieController#recherche`).
// `extrait` : la fenêtre du message centrée sur le premier mot trouvé
// (`Messagerie::Extrait`, comme la v1) ; `mots` : ce que l'écran y surligne.
export type Resultat = {
  id: number;
  extrait: string;
  created_at: string;
  fil_racine_id: number | null;
  // Une racine, ou une réponse envoyée aussi dans le canal : elle s'ouvre dans le canal.
  dans_le_flux: boolean;
  auteur: { id: number; name: string } | null;
};
export type Recherche = { auteurs: { id: number; name: string }[]; mots: string[]; resultats: Resultat[]; plafond: boolean };
export function useRecherche(hubId: number | null, lieu: Lieu, id: number, q: string, de: number | null) {
  const mots = q.trim();
  return useQuery<Recherche>({
    queryKey: [...base(hubId), "recherche", lieu, id, mots, de],
    queryFn: ({ signal }) => {
      const p = new URLSearchParams();
      if (mots) p.set("q", mots);
      if (de) p.set("author", String(de));
      const qs = p.toString();
      return api(`${chemin(lieu, id)}/search${qs ? `?${qs}` : ""}`, { signal, hubId });
    },
    placeholderData: (precedent) => precedent,
  });
}

// Le battement d'un écran visible (`presence_controller.js` en v1) : toutes les
// minutes tant que l'onglet est visible (TanStack Query s'arrête quand il est
// caché), il dit lesquelles des personnes affichées sont en ligne.
export const BATTEMENT = 60_000;
export function usePresence(hubId: number | null, ids: number[]) {
  const cle = [...new Set(ids)].sort((a, b) => a - b);
  return useQuery<Set<number>>({
    queryKey: [...base(hubId), "presence", cle.join(",")],
    queryFn: ({ signal }) =>
      api<{ en_ligne: number[] }>("/my/messaging/presence", { method: "POST", hubId, signal, body: { ids: cle } }).then((r) => new Set(r.en_ligne)),
    enabled: cle.length > 0,
    refetchInterval: BATTEMENT,
    placeholderData: (precedent) => precedent,
  });
}
