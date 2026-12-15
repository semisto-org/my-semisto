import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";

// « Signets » (v2) : mes signets du hub courant, dans l'ordre où je les ai
// posés (le plus récent d'abord), et le retrait d'un signet. Les mêmes routes
// que l'API (GET /my/bookmarks, DELETE /recordings/:id/bookmark).

export type Bookmark = {
  id: number;
  type: string;
  type_label: string;
  title: string | null;
  project: string | null;
  project_id: number | null;
  // React path relative to `/app` when LienV2 knows one; otherwise open via /ouvrir.
  lien?: string | null;
};

const KEY = ["my", "bookmarks"] as const;

export const useBookmarks = () =>
  useQuery({ queryKey: KEY, queryFn: ({ signal }) => api<{ bookmarks: Bookmark[] }>("/my/bookmarks", { signal }).then((r) => r.bookmarks) });

export function useRemoveBookmark() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api(`/recordings/${id}/bookmark`, { method: "DELETE" }),
    onSuccess: (_r, id) => client.setQueryData<Bookmark[]>(KEY, (old) => old?.filter((b) => b.id !== id)),
    // Un élément disparu entre-temps (404) : sa ligne s'en va tout de suite, comme
    // sur un succès (l'écran place le focus d'après cette liste), puis la liste se relit.
    onError: (x, id) => {
      if (!(x instanceof ApiError && x.status === 404)) return;
      client.setQueryData<Bookmark[]>(KEY, (old) => old?.filter((b) => b.id !== id));
      void client.invalidateQueries({ queryKey: KEY });
    },
  });
}
