import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Mes notes » (v2), le carnet personnel de ce hub, en onglets : la lecture
// (GET /my/notes), l'écriture du contenu (PUT /my/notes {id, body}) et les
// gestes des onglets (/my/notes/tabs : créer, renommer, supprimer, déplacer),
// comme la v1 `NotesController`. Les types suivent l'OpenAPI.

// `editable_here: false`: the note holds v1 markup (checklists, attachments,
// tables, highlights…) that the app's editor would strip. It is shown read-only (`html`, the server render)
// and written in the v1 screen; the server refuses the screen's PUT anyway.
export type NoteTab = {
  id: number;
  title: string;
  position: number;
  body: string;
  updated_at: string | null;
  editable_here: boolean;
  html?: string | null;
};
type Notes = { note: NoteTab; tabs: NoteTab[] };

const KEY = ["my-notes"] as const;

export const useMyNotes = () =>
  useQuery({
    queryKey: KEY,
    queryFn: ({ signal }) => api<Notes>("/my/notes", { signal }).then((r) => r.tabs),
  });

// An emptied note still has to travel: the API requires a body.
export const bodyOf = (html: string) => (html.trim() ? html : "<p></p>");

export const saveNoteBody = (id: number, html: string, keepalive = false) =>
  api<{ note: NoteTab }>("/my/notes", { method: "PUT", body: { id, body: bodyOf(html) }, keepalive });

// Every gesture writes back what the server answered, without a refetch: an
// open editor keeps its caret, and the next tab opens on its saved body.
function useTabs() {
  const client = useQueryClient();
  const put = (tab: NoteTab) => client.setQueryData<NoteTab[]>(KEY, (tabs) => tabs?.map((t) => (t.id === tab.id ? tab : t)));
  const replace = (tabs: NoteTab[]) =>
    client.setQueryData<NoteTab[]>(KEY, (old) => tabs.map((t) => ({ ...t, body: old?.find((o) => o.id === t.id)?.body ?? t.body })));
  return { client, put, replace };
}

export function useSaveNoteBody() {
  const { put } = useTabs();
  return useMutation({ mutationFn: ({ id, html }: { id: number; html: string }) => saveNoteBody(id, html), onSuccess: (r) => put(r.note) });
}

export function useAddTab() {
  const { client } = useTabs();
  return useMutation({
    mutationFn: () => api<{ note: NoteTab }>("/my/notes/tabs", { method: "POST", body: {} }),
    onSuccess: (r) => client.setQueryData<NoteTab[]>(KEY, (tabs) => [...(tabs ?? []), r.note]),
  });
}

export function useRenameTab() {
  const { client } = useTabs();
  return useMutation({
    mutationFn: ({ id, title }: { id: number; title: string }) => api<{ note: NoteTab }>(`/my/notes/tabs/${id}`, { method: "PATCH", body: { title } }),
    // The editor may be ahead of the server: only the title changes here.
    onSuccess: (r) => client.setQueryData<NoteTab[]>(KEY, (tabs) => tabs?.map((t) => (t.id === r.note.id ? { ...t, title: r.note.title } : t))),
  });
}

// What the editor held when it closed, before the server confirms it.
export function useKeepBody() {
  const client = useQueryClient();
  return (id: number, html: string) => client.setQueryData<NoteTab[]>(KEY, (tabs) => tabs?.map((t) => (t.id === id ? { ...t, body: html } : t)));
}

export function useDeleteTab() {
  const { replace } = useTabs();
  return useMutation({
    mutationFn: (id: number) => api<{ tabs: NoteTab[] }>(`/my/notes/tabs/${id}`, { method: "DELETE" }),
    onSuccess: (r) => replace(r.tabs),
  });
}

export function useMoveTab() {
  const { replace } = useTabs();
  return useMutation({
    mutationFn: ({ id, position }: { id: number; position: number }) =>
      api<{ tabs: NoteTab[] }>(`/my/notes/tabs/${id}/move`, { method: "PATCH", body: { position } }),
    onSuccess: (r) => replace(r.tabs),
  });
}
