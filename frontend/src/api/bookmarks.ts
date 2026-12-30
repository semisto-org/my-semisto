import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";

// « Signets » (v2) : mes signets du hub courant, dans l'ordre où je les ai
// posés (le plus récent d'abord), et le retrait d'un signet, quoi qu'il marque :
// un élément de projet, un contact, un mail (GET /my/bookmarks, DELETE /my/bookmarks/:bookmark_id).

export type Bookmark = {
  bookmark_id: number;
  /** Of the recording, or of the conversation when it is an email. */
  id: number;
  type: string;
  type_label: string;
  title: string | null;
  /** An email: who it is with, and its mailbox. */
  detail: string | null;
  project: string | null;
  project_id: number | null;
  // React path relative to `/app` when LienV2 knows one; otherwise open via /ouvrir.
  lien?: string | null;
};

const KEY = ["my", "bookmarks"] as const;

export const useBookmarks = () =>
  useQuery({ queryKey: KEY, queryFn: ({ signal }) => api<{ bookmarks: Bookmark[] }>("/my/bookmarks", { signal }).then((r) => r.bookmarks) });

/** What it is, then where: « Mail · Camille Dupont · Wallonie ». */
export const bookmarkMeta = (b: Bookmark, named = true) => [named ? b.type_label : null, b.detail, b.project].filter(Boolean).join(" · ");

/** Puts my bookmark on what `path` designates, or takes it off. */
export function useSetBookmark(path: string, onDone: (bookmarked: boolean) => void) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (bookmarked: boolean) => api(`${path}/bookmark`, { method: bookmarked ? "POST" : "DELETE" }),
    onSuccess: (_, bookmarked) => {
      onDone(bookmarked);
      void client.invalidateQueries({ queryKey: KEY });
    },
  });
}

export function useRemoveBookmark() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api(`/my/bookmarks/${id}`, { method: "DELETE" }),
    onSuccess: (_r, id) => client.setQueryData<Bookmark[]>(KEY, (old) => old?.filter((b) => b.bookmark_id !== id)),
    // Un élément disparu entre-temps (404) : sa ligne s'en va tout de suite, comme
    // sur un succès (l'écran place le focus d'après cette liste), puis la liste se relit.
    onError: (x, id) => {
      if (!(x instanceof ApiError && x.status === 404)) return;
      client.setQueryData<Bookmark[]>(KEY, (old) => old?.filter((b) => b.bookmark_id !== id));
      void client.invalidateQueries({ queryKey: KEY });
    },
  });
}
