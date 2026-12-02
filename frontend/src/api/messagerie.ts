import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La Messagerie, dans un hub (app/controllers/api/v1/my_messaging_controller.rb) :
// GET /my/messaging (la colonne), GET /my/messaging/{channels|pings}/:id (le fil,
// `before` pour l'historique), POST …/messages (écrire), POST …/read (marquer lu).
// Sans `hubId`, le serveur prend le hub de la session, comme l'écran v1.

export type Lieu = "canal" | "direct";
export type Personne = { id: number; name: string };

export type LigneCanal = { lieu: "canal"; id: number; nom: string; projet_id: number; non_lus: number; sourdine: boolean };
export type LigneDirect = {
  lieu: "direct";
  id: number;
  nom: string;
  groupe: boolean;
  participants: Personne[];
  non_lus: number;
  sourdine: boolean;
};
export type Ligne = LigneCanal | LigneDirect;

export type Sommaire = {
  hub: { id: number; name: string };
  non_lus: Ligne[];
  favoris: LigneCanal[];
  qg: { titre: string; canaux: LigneCanal[] } | null;
  sections: { cle: string; titre: string | null; couleur: string | null; canaux: LigneCanal[] }[];
  directs: LigneDirect[];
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
  pieces: boolean;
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
  participants?: Personne[];
  v1: string;
};

export type Fenetre = { conversation: Conversation; messages: Message[]; plus_anciens: boolean; frontiere_id: number | null };

// Le temps réel de la v1 passe par des flux Turbo (du HTML) : l'app React relit
// toutes les 10 s, et TanStack Query s'arrête tout seul quand l'onglet est caché.
export const RAFRAICHIR = 10_000;

const chemin = (lieu: Lieu, id: number) => `/my/messaging/${lieu === "canal" ? "channels" : "pings"}/${id}`;
const base = (hubId: number | null) => ["messagerie", hubId ?? "session"] as const;

export function useSommaire(hubId: number | null, enabled = true) {
  return useQuery<Sommaire>({
    queryKey: [...base(hubId), "sommaire"],
    queryFn: ({ signal }) => api<{ messagerie: Sommaire }>("/my/messaging", { signal, hubId }).then((r) => r.messagerie),
    refetchInterval: RAFRAICHIR,
    placeholderData: (precedent) => precedent,
    enabled,
  });
}

// Le premier écran : les derniers messages, relus toutes les 10 s.
export function useFil(hubId: number | null, lieu: Lieu, id: number) {
  return useQuery<Fenetre>({
    queryKey: [...base(hubId), "fil", lieu, id],
    queryFn: ({ signal }) => api<Fenetre>(chemin(lieu, id), { signal, hubId }),
    refetchInterval: RAFRAICHIR,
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
    mutationFn: (c: { lieu: Lieu; id: number; html: string; reponseA?: number | null }) =>
      api<{ message: Message }>(`${chemin(c.lieu, c.id)}/messages`, {
        method: "POST",
        hubId,
        body: c.reponseA ? { rich_body: c.html, reply_to_id: c.reponseA } : { rich_body: c.html },
      }),
    // Rendre la promesse garde l'envoi « en cours » jusqu'au fil rechargé.
    onSettled: (_r, _e, c) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", c.lieu, c.id] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
      ]),
  });
}

// Les gestes sur un message déjà parti passent par les portes d'avant la v2 :
// /recordings/:salon/lines/:id (salon) et /pings/:ping/messages/:id (direct).
export type Geste =
  | { quoi: "modifier"; html: string }
  | { quoi: "supprimer" }
  | { quoi: "reagir"; contenu: string }
  | { quoi: "retirer"; reaction: number }
  | { quoi: "masquer" };
export type Cible = { lieu: Lieu; conversation: number; message: number };

// La grille de réaction du menu ··· de la v1 (`Boost::QUICK_MENU`).
export const REACTIONS = ["🙌", "👍", "👏", "👋", "❤️", "😂", "😊", "🎉"] as const;

const cheminMessage = (c: Cible) =>
  c.lieu === "canal" ? `/recordings/${c.conversation}/lines/${c.message}` : `/pings/${c.conversation}/messages/${c.message}`;

export function agir(hubId: number | null, cible: Cible, geste: Geste): Promise<unknown> {
  const url = cheminMessage(cible);
  switch (geste.quoi) {
    case "modifier":
      return api(url, { method: "PATCH", hubId, body: { rich_body: geste.html } });
    case "supprimer":
      return api(url, { method: "DELETE", hubId });
    case "reagir":
      return api(`${url}/boost`, { method: "POST", hubId, body: { content: geste.contenu } });
    case "retirer":
      return api(`${url}/boost`, { method: "DELETE", hubId, body: { boost_id: geste.reaction } });
    case "masquer":
      return api(`${url}/preview`, { method: "DELETE", hubId });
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

export function useMentionnables(hubId: number | null, lieu: Lieu, id: number, enabled: boolean) {
  return useQuery<Mentionnable[]>({
    queryKey: [...base(hubId), "mentionnables", lieu, id],
    queryFn: ({ signal }) => api<{ mentionnables: Mentionnable[] }>(`${chemin(lieu, id)}/mentionables`, { signal, hubId }).then((r) => r.mentionnables),
    staleTime: 5 * 60_000,
    enabled,
  });
}
