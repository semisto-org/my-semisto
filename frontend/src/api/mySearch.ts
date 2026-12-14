import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/search, tous hubs fusionnés ou un seul (app/models/recherche_personnelle.rb).
// Même index et même règle d'accès que l'écran v1, hub par hub : les contenus, et les
// sections projets, conversations (chat et messages directs) et contacts de la page v1.

export type Outil = "messages" | "todos" | "cards" | "files" | "events" | "checkins" | "chats" | "comments";
export type Tri = "best_match" | "most_recent";
export type Periode = "last_12_months" | "all_time";

export type Resultat = {
  id: number;
  hub_id: number;
  type: string;
  type_label: string;
  title: string;
  annule: boolean;
  contenant: string | null;
  extrait: { texte: string; trouve: boolean }[] | null;
  projet: { id: number; name: string };
  auteur: string | null;
  date: string;
  // Les extras par type de la v1 (ISC-176).
  evenement: { debut: string | null; toute_la_journee: boolean } | null;
  tache: { faite: boolean; assignes: string[] } | null;
};

export type Segment = { texte: string; trouve: boolean };

// Une ligne de chat ou un message direct (hors des contenus : leur propre section).
export type Conversation = {
  kind: "chat" | "ping";
  label: string;
  extrait: Segment[];
  auteur: string | null;
  date: string;
  lieu: string;
  // Le chemin de la Messagerie, ancre du message comprise (`/app/messagerie/...`).
  url: string;
  hub_id: number;
};

export type ProjetTrouve = { id: number; name: string; hub_id: number };
export type ContactTrouve = { id: number; nom: string; email: string | null; hub_id: number };

export type Recherche = {
  q: string;
  outil: Outil | null;
  tri: Tri;
  periode: Periode;
  // L'auteur retenu (id), ou null ; `personne_ignoree` : celui qu'on a demandé n'est pas dans ces hubs.
  personne: number | null;
  personne_ignoree: boolean;
  sans_chats: boolean;
  archives: boolean;
  // Le hub retenu quand on cherche dans un seul.
  hub_id: number | null;
  // Les projets retenus par le filtre (ceux que je peux lire).
  projets: { id: number; name: string }[];
  hubs: { id: number; name: string }[];
  outils: { key: Outil; label: string }[];
  resultats: Resultat[];
  // Plus de résultats que le plafond (100) : on invite à préciser.
  tronque: boolean;
  projets_trouves: ProjetTrouve[];
  conversations: Conversation[];
  contacts: ContactTrouve[];
  facettes: { personnes: { id: number; name: string }[]; projets: { id: number; name: string; hub_id: number }[] };
};

export type Criteres = {
  q: string;
  outil: Outil | null;
  tri: Tri;
  periode: Periode;
  // Un id d'auteur, ou "".
  personne: string;
  sansChats: boolean;
  archives: boolean;
  // Des ids de projets.
  projets: string[];
  // Un id de hub, ou "" pour tous mes hubs.
  hub: string;
};

export function useRecherche(c: Criteres) {
  return useQuery<Recherche>({
    queryKey: ["my-search", c.q, c.outil, c.tri, c.periode, c.personne, c.sansChats, c.archives, c.projets, c.hub],
    queryFn: ({ signal }) => {
      const p = new URLSearchParams({ q: c.q, tri: c.tri, periode: c.periode });
      if (c.outil) p.set("outil", c.outil);
      if (c.personne) p.set("personne", c.personne);
      if (c.sansChats) p.set("sans_chats", "1");
      if (c.archives) p.set("archives", "1");
      if (c.projets.length > 0) p.set("projets", c.projets.join(","));
      if (c.hub) p.set("hub_id", c.hub);
      return api<{ my_search: Recherche }>(`/my/search?${p}`, { signal }).then((r) => r.my_search);
    },
    enabled: c.q !== "",
    // Changer un filtre garde les listes de filtres (et le focus dans leur champ) pendant la relecture.
    placeholderData: keepPreviousData,
  });
}
