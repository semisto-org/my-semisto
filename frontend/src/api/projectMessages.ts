import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects/:id/messages : l'onglet « Messages » d'un projet,
// résolu dans le hub du projet (app/models/messages_du_projet.rb).

export type MessageCategory = { id: number | null; label: string };

export type TableMessage = {
  id: number;
  title: string;
  category: MessageCategory | null;
  auteur: { id: number; name: string } | null;
  created_at: string;
  extrait: string | null;
  commentaires: number;
  epingle: boolean;
  lu: boolean;
};

export type ProjectMessages = {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  outils: { taches: number | null; documents: number | null };
  tableaux: { id: number; title: string }[];
  tableau: { id: number; title: string } | null;
  brouillons: { id: number; title: string | null; publish_at: string | null; extrait: string | null }[];
  categories: { id: number; label: string }[];
  messages: TableMessage[];
};

// Server-side sorts still supported by the API. The Messages screen always uses
// the default (« newest ») and no longer exposes a « Trier par… » control.
export const MESSAGES_SORTS = [
  { valeur: "newest", libelle: "Message le plus récent" },
  { valeur: "latest_comment", libelle: "Dernier commentaire" },
  { valeur: "alpha", libelle: "Alphabétique (A–Z)" },
] as const;
export type MessageSort = (typeof MESSAGES_SORTS)[number]["valeur"];
export const knownSort = (v: string | null): MessageSort => MESSAGES_SORTS.find((t) => t.valeur === v)?.valeur ?? "newest";

// `tableau` : l'un des tableaux du projet (le premier si absent). `q` : le « Filtrer… » de la v1 (titre et corps,
// accents ignorés, épinglés compris) ; `tri` : optional override (default « newest », never sent as a query param).
export function useProjectMessages(id: number, table: string | null = null, { q = "", tri: sort = "newest" }: { q?: string; tri?: MessageSort } = {}) {
  const query = new URLSearchParams();
  if (table) query.set("board", table);
  if (q.trim()) query.set("q", q.trim());
  if (sort !== "newest") query.set("sort", sort);
  const continuation = query.toString() ? `?${query.toString()}` : "";
  return useQuery<ProjectMessages>({
    queryKey: ["project-messages", id, table, q.trim(), sort],
    queryFn: ({ signal }) =>
      api<{ project_messages: ProjectMessages }>(`/my/projects/${id}/messages${continuation}`, { signal }).then((r) => r.project_messages),
    enabled: Number.isInteger(id) && id > 0,
    // Changer de tableau, de tri ou de filtre garde l'écran monté (en-tête, onglets, focus) le
    // temps de charger le suivant.
    placeholderData: keepPreviousData,
  });
}

export type TableCategory = { id: number; name: string; emoji: string | null; position: number; label: string };

// « Modifier les catégories… » (v1 message_categories) : le référentiel du projet, par l'API des tableaux de messages
// (amorcé depuis la graine du hub, comme à l'ouverture de l'écran v1).
export function useTableCategories(tableId: number | null, hubId: number | null) {
  return useQuery<TableCategory[]>({
    queryKey: ["message-board-categories", tableId],
    queryFn: ({ signal }) => api<{ categories: TableCategory[] }>(`/message_boards/${tableId}/categories`, { signal, hubId }).then((r) => r.categories),
    enabled: tableId !== null && hubId !== null,
  });
}

type CategoryAction =
  | { geste: "ajouter"; tableauId: number; hubId: number; name: string; emoji: string }
  | { geste: "renommer"; tableauId: number; hubId: number; id: number; name: string; emoji: string }
  | { geste: "supprimer"; tableauId: number; hubId: number; id: number };

export function useCategoryAction(projectId: number, after?: () => void) {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (g: CategoryAction) => {
      const base = `/message_boards/${g.tableauId}/categories`;
      if (g.geste === "ajouter") return api(base, { method: "POST", body: { name: g.name, emoji: g.emoji }, hubId: g.hubId });
      if (g.geste === "renommer") return api(`${base}/${g.id}`, { method: "PATCH", body: { name: g.name, emoji: g.emoji }, hubId: g.hubId });
      return api(`${base}/${g.id}`, { method: "DELETE", hubId: g.hubId });
    },
    onSuccess: (_r, g) => {
      void qc.invalidateQueries({ queryKey: ["message-board-categories", g.tableauId] });
      void qc.invalidateQueries({ queryKey: ["project-messages", projectId] });
      after?.();
    },
  });
}
