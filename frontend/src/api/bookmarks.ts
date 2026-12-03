import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";

// « Signets » (v2) : mes signets du hub courant, dans l'ordre où je les ai
// posés (le plus récent d'abord), et le retrait d'un signet. Les mêmes routes
// que l'API (GET /my/bookmarks, DELETE /recordings/:id/bookmark).

export type Bookmark = { id: number; type: string; type_label: string; title: string | null; project: string | null; project_id: number | null };

const KEY = ["my", "bookmarks"] as const;

export const useBookmarks = () =>
  useQuery({ queryKey: KEY, queryFn: ({ signal }) => api<{ bookmarks: Bookmark[] }>("/my/bookmarks", { signal }).then((r) => r.bookmarks) });

export function useRemoveBookmark() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api(`/recordings/${id}/bookmark`, { method: "DELETE" }),
    onSuccess: (_r, id) => client.setQueryData<Bookmark[]>(KEY, (old) => old?.filter((b) => b.id !== id)),
    // Un élément disparu entre-temps (404) : la liste se relit, la ligne s'en va.
    onError: (x) => {
      if (x instanceof ApiError && x.status === 404) void client.invalidateQueries({ queryKey: KEY });
    },
  });
}
