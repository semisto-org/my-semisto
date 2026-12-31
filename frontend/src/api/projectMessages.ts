import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects/:id/messages : l'onglet « Messages » d'un projet,
// résolu dans le hub du projet (app/models/project_messages.rb).

export type MessageCategory = { id: number | null; label: string };

export type TableMessage = {
  id: number;
  title: string;
  category: MessageCategory | null;
  author: { id: number; name: string } | null;
  created_at: string;
  excerpt: string | null;
  comments: number;
  pinned: boolean;
  read: boolean;
};

export type ProjectMessages = {
  project: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  tools: { tasks: number | null; documents: number | null };
  tables: { id: number; title: string }[];
  table: { id: number; title: string } | null;
  drafts: { id: number; title: string | null; publish_at: string | null; excerpt: string | null }[];
  categories: { id: number; label: string }[];
  messages: TableMessage[];
};

// Server-side sorts still supported by the API. The Messages screen always uses
// the default (« newest ») and no longer exposes a « Trier par… » control.
export const MESSAGES_SORTS = [
  { value: "newest", label: "Message le plus récent" },
  { value: "latest_comment", label: "Dernier commentaire" },
  { value: "alpha", label: "Alphabétique (A–Z)" },
] as const;
export type MessageSort = (typeof MESSAGES_SORTS)[number]["value"];
export const knownSort = (v: string | null): MessageSort => MESSAGES_SORTS.find((t) => t.value === v)?.value ?? "newest";

// `tableau` : l'un des tableaux du projet (le premier si absent). `q` : le « Filtrer… » de la v1 (titre et corps,
// accents ignorés, épinglés compris) ; `tri` : optional override (default « newest », never sent as a query param).
export function useProjectMessages(id: number, table: string | null = null, { q = "", sort_order: sort = "newest" }: { q?: string; sort_order?: MessageSort } = {}) {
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
  | { gesture: "ajouter"; tableId: number; hubId: number; name: string; emoji: string }
  | { gesture: "renommer"; tableId: number; hubId: number; id: number; name: string; emoji: string }
  | { gesture: "supprimer"; tableId: number; hubId: number; id: number };

export function useCategoryAction(projectId: number, after?: () => void) {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (g: CategoryAction) => {
      const base = `/message_boards/${g.tableId}/categories`;
      if (g.gesture === "ajouter") return api(base, { method: "POST", body: { name: g.name, emoji: g.emoji }, hubId: g.hubId });
      if (g.gesture === "renommer") return api(`${base}/${g.id}`, { method: "PATCH", body: { name: g.name, emoji: g.emoji }, hubId: g.hubId });
      return api(`${base}/${g.id}`, { method: "DELETE", hubId: g.hubId });
    },
    onSuccess: (_r, g) => {
      void qc.invalidateQueries({ queryKey: ["message-board-categories", g.tableId] });
      void qc.invalidateQueries({ queryKey: ["project-messages", projectId] });
      after?.();
    },
  });
}
