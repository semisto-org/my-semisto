import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects/:id/messages : l'onglet « Messages » d'un projet,
// résolu dans le hub du projet (app/models/messages_du_projet.rb).

export type CategorieMessage = { id: number | null; label: string };

export type MessageDuTableau = {
  id: number;
  title: string;
  category: CategorieMessage | null;
  auteur: { id: number; name: string } | null;
  created_at: string;
  extrait: string | null;
  commentaires: number;
  epingle: boolean;
  lu: boolean;
};

export type MessagesDuProjet = {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  outils: { taches: number | null; documents: number | null };
  tableaux: { id: number; title: string }[];
  tableau: { id: number; title: string } | null;
  brouillons: { id: number; title: string | null; publish_at: string | null; extrait: string | null }[];
  categories: { id: number; label: string }[];
  messages: MessageDuTableau[];
};

// Server-side sorts still supported by the API. The Messages screen always uses
// the default (« newest ») and no longer exposes a « Trier par… » control.
export const TRIS_MESSAGES = [
  { valeur: "newest", libelle: "Message le plus récent" },
  { valeur: "latest_comment", libelle: "Dernier commentaire" },
  { valeur: "alpha", libelle: "Alphabétique (A–Z)" },
] as const;
export type TriMessages = (typeof TRIS_MESSAGES)[number]["valeur"];
export const triConnu = (v: string | null): TriMessages => TRIS_MESSAGES.find((t) => t.valeur === v)?.valeur ?? "newest";

// `tableau` : l'un des tableaux du projet (le premier si absent). `q` : le « Filtrer… » de la v1 (titre et corps,
// accents ignorés, épinglés compris) ; `tri` : optional override (default « newest », never sent as a query param).
export function useMessagesDuProjet(id: number, tableau: string | null = null, { q = "", tri = "newest" }: { q?: string; tri?: TriMessages } = {}) {
  const requete = new URLSearchParams();
  if (tableau) requete.set("tableau", tableau);
  if (q.trim()) requete.set("q", q.trim());
  if (tri !== "newest") requete.set("tri", tri);
  const suite = requete.toString() ? `?${requete.toString()}` : "";
  return useQuery<MessagesDuProjet>({
    queryKey: ["project-messages", id, tableau, q.trim(), tri],
    queryFn: ({ signal }) =>
      api<{ project_messages: MessagesDuProjet }>(`/my/projects/${id}/messages${suite}`, { signal }).then((r) => r.project_messages),
    enabled: Number.isInteger(id) && id > 0,
    // Changer de tableau, de tri ou de filtre garde l'écran monté (en-tête, onglets, focus) le
    // temps de charger le suivant.
    placeholderData: keepPreviousData,
  });
}

export type CategorieDuTableau = { id: number; name: string; emoji: string | null; position: number; label: string };

// « Modifier les catégories… » (v1 message_categories) : le référentiel du projet, par l'API des tableaux de messages
// (amorcé depuis la graine du hub, comme à l'ouverture de l'écran v1).
export function useCategoriesDuTableau(tableauId: number | null, hubId: number | null) {
  return useQuery<CategorieDuTableau[]>({
    queryKey: ["message-board-categories", tableauId],
    queryFn: ({ signal }) => api<{ categories: CategorieDuTableau[] }>(`/message_boards/${tableauId}/categories`, { signal, hubId }).then((r) => r.categories),
    enabled: tableauId !== null && hubId !== null,
  });
}

type GesteCategorie =
  | { geste: "ajouter"; tableauId: number; hubId: number; name: string; emoji: string }
  | { geste: "renommer"; tableauId: number; hubId: number; id: number; name: string; emoji: string }
  | { geste: "supprimer"; tableauId: number; hubId: number; id: number };

export function useGesteCategorie(projetId: number, apres?: () => void) {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteCategorie) => {
      const base = `/message_boards/${g.tableauId}/categories`;
      if (g.geste === "ajouter") return api(base, { method: "POST", body: { name: g.name, emoji: g.emoji }, hubId: g.hubId });
      if (g.geste === "renommer") return api(`${base}/${g.id}`, { method: "PATCH", body: { name: g.name, emoji: g.emoji }, hubId: g.hubId });
      return api(`${base}/${g.id}`, { method: "DELETE", hubId: g.hubId });
    },
    onSuccess: (_r, g) => {
      void qc.invalidateQueries({ queryKey: ["message-board-categories", g.tableauId] });
      void qc.invalidateQueries({ queryKey: ["project-messages", projetId] });
      apres?.();
    },
  });
}
