import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/search, tous hubs fusionnés (app/models/recherche_personnelle.rb).
// Même index et même règle d'accès que l'écran v1, hub par hub.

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

export type Recherche = {
  q: string;
  outil: Outil | null;
  tri: Tri;
  periode: Periode;
  hubs: { id: number; name: string }[];
  outils: { key: Outil; label: string }[];
  resultats: Resultat[];
  // Plus de résultats que le plafond (100) : on invite à préciser.
  tronque: boolean;
};

export type Criteres = { q: string; outil: Outil | null; tri: Tri; periode: Periode };

export function useRecherche(c: Criteres) {
  return useQuery<Recherche>({
    queryKey: ["my-search", c.q, c.outil, c.tri, c.periode],
    queryFn: ({ signal }) => {
      const p = new URLSearchParams({ q: c.q, tri: c.tri, periode: c.periode });
      if (c.outil) p.set("outil", c.outil);
      return api<{ my_search: Recherche }>(`/my/search?${p}`, { signal }).then((r) => r.my_search);
    },
    enabled: c.q !== "",
  });
}
