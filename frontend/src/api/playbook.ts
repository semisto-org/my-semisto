import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { RecordingThread } from "./recordingThread";

// Le Playbook du hub courant (app/models/playbook_view.rb), ce que lisent les
// écrans v1 /playbook, /playbook/chapters/:id, /playbook/pages/:id et son
// historique :
//   · GET  /my/playbook : l'accueil (pages clés à lire, sommaire) ;
//   · GET  /my/playbook/chapters/:id : un chapitre et ses pages ;
//   · GET  /my/playbook/pages/:id : une page, son fil ; l'ouvrir compte une visite ;
//   · GET  /my/playbook/pages/:id/history : ses versions ;
//   · POST /my/playbook/pages/:id/read : « J'ai lu » sur une page clé.
// Les libellés arrivent écrits (i18n de la v1) ; `body_html` et
// `description_html` sont rendus et assainis côté serveur, puis repassés par
// `htmlPlaybook` avant d'être injectés. Écrire (chapitres, co-auteurs, pages,
// ordre, corbeille) passe par app/controllers/api/v1/my_playbook_edition_controller.rb.

export type Status = { cle: "draft" | "review" | "published"; libelle: string };
export type Person = { id: number; nom: string; avatar_url: string | null };
export type PageLink = { id: number; titre: string; lien: string };

export type TableOfContents = {
  chapters: { id: number; titre: string; lien: string; pages: (PageLink & { statut: Status | null })[] }[];
  gestion: boolean;
};

export type PlaybookHome = {
  sommaire: TableOfContents;
  to_read: PageLink[];
  to_read_title: string | null;
  // Admin du hub : nouveau chapitre, corbeille.
  gestion: boolean;
};

export type PlaybookChapter = {
  sommaire: TableOfContents;
  id: number;
  titre: string;
  description_html: string | null;
  coauthors: Person[];
  pages: (PageLink & { statut: Status | null; cle: boolean; authors: string })[];
  // ecrire : nouvelle page et ordre des pages (admin ou co-auteur) ; modifier : le chapitre (admin).
  gestes: { write: boolean; modifier: boolean };
};

export type PagePlaybook = {
  sommaire: TableOfContents;
  id: number;
  titre: string;
  chapitre: { id: number; titre: string; lien: string };
  authors: Person[];
  mis_a_jour: string;
  historique: { libelle: string; lien: string } | null;
  statut: Status | null;
  revision: { texte: string; echue: boolean } | null;
  body_html: string | null;
  page_key: { lue: string | null; invite: string; lecteurs: { titre: string; noms: string | null } | null } | null;
  previous: { titre: string; lien: string } | null;
  following: { titre: string; lien: string } | null;
  comment_prompt: string;
  hub_id: number;
  fil: RecordingThread;
  // Commenter et suivre écrivent dans le QG : faux pour qui le lit sans pouvoir y écrire.
  open_thread: boolean;
  gestes: { modifier: boolean };
};

export type PlaybookHistory = {
  sommaire: TableOfContents;
  id: number;
  titre: string;
  lien: string;
  intro: string;
  vide: string;
  versions: {
    author: Person;
    libelle: string;
    titre: { avant: string; apres: string } | null;
    chunks: { genre: "egal" | "retire" | "ajoute"; texte: string }[];
  }[];
};

export const PLAYBOOK = ["playbook"] as const;
export const playbookPageKey = (id: number) => ["playbook", "page", id] as const;
const valid = (id: number) => Number.isInteger(id) && id > 0;

export function usePlaybook() {
  return useQuery<PlaybookHome>({
    queryKey: [...PLAYBOOK, "accueil"],
    queryFn: ({ signal }) => api<{ playbook: PlaybookHome }>("/my/playbook", { signal }).then((r) => r.playbook),
  });
}

export function usePlaybookChapter(id: number) {
  return useQuery<PlaybookChapter>({
    queryKey: [...PLAYBOOK, "chapitre", id],
    queryFn: ({ signal }) => api<{ playbook_chapter: PlaybookChapter }>(`/my/playbook/chapters/${id}`, { signal }).then((r) => r.playbook_chapter),
    enabled: valid(id),
  });
}

export function usePagePlaybook(id: number) {
  return useQuery<PagePlaybook>({
    queryKey: playbookPageKey(id),
    queryFn: ({ signal }) => api<{ playbook_page: PagePlaybook }>(`/my/playbook/pages/${id}`, { signal }).then((r) => r.playbook_page),
    enabled: valid(id),
  });
}

export function usePlaybookHistory(id: number) {
  return useQuery<PlaybookHistory>({
    queryKey: [...PLAYBOOK, "historique", id],
    queryFn: ({ signal }) => api<{ playbook_history: PlaybookHistory }>(`/my/playbook/pages/${id}/history`, { signal }).then((r) => r.playbook_history),
    enabled: valid(id),
  });
}

// « J'ai lu » : la page revient à jour ; l'accueil (pages clés à lire) se recharge.
export function useJaiRead(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ playbook_page: PagePlaybook; notice: string }>(`/my/playbook/pages/${id}/read`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData(playbookPageKey(id), r.playbook_page);
      void client.invalidateQueries({ queryKey: [...PLAYBOOK, "accueil"] });
    },
  });
}

// Écrire

export type RichText = { editable: boolean; source_html: string | null };
export type Member = { id: number; nom: string };
export type PossibleStatus = { cle: Status["cle"]; libelle: string };

export type ChapterEditing = {
  id: number;
  titre: string;
  lien: string;
  description: RichText;
  // Le formulaire v1 : il garde les pièces jointes, et sait en ajouter.
  v1: string;
  coauthors: Member[];
  candidates: Member[];
  rang: { position: number; total: number };
};

export type NewPage = {
  chapitre: { id: number; titre: string; lien: string };
  statuses: PossibleStatus[];
  membres: Member[];
  authors: number[];
};

export type PageEditing = {
  id: number;
  titre: string;
  lien: string;
  chapitre: { id: number; titre: string; lien: string };
  corps: RichText;
  v1: string;
  statut: Status["cle"];
  page_key: boolean;
  reviewed_on: string | null;
  authors: number[];
  statuses: PossibleStatus[];
  membres: Member[];
};

export type Trash = {
  intro: string;
  vide: string;
  elements: { id: number; titre: string; genre: string; chapitre: string | null; deleted_on: string }[];
};

export type PageToWrite = { title: string; body?: string; status: Status["cle"]; key_page: boolean; review_on: string | null; author_ids: number[] };
export type Direction = "up" | "down";

const chapterEditingKey = (id: number) => ["playbook", "edition-chapitre", id] as const;
const TRASH = ["playbook", "corbeille"] as const;

// Après une écriture, tout le Playbook se relit (sommaire, chapitres, pages).
function useReread() {
  const client = useQueryClient();
  return () => client.invalidateQueries({ queryKey: PLAYBOOK });
}

export function useChapterEditing(id: number) {
  return useQuery<ChapterEditing>({
    queryKey: chapterEditingKey(id),
    queryFn: ({ signal }) => api<{ playbook_chapter_edit: ChapterEditing }>(`/my/playbook/chapters/${id}/edit`, { signal }).then((r) => r.playbook_chapter_edit),
    enabled: valid(id),
  });
}

export function useCreateChapter() {
  const reread = useReread();
  return useMutation({
    mutationFn: (c: { title: string; description: string }) =>
      api<{ playbook_chapter: PlaybookChapter; notice: string }>("/my/playbook/chapters", { method: "POST", body: c }),
    onSuccess: () => void reread(),
  });
}

export function useEditChapter(id: number) {
  const reread = useReread();
  return useMutation({
    mutationFn: (c: { title: string; description?: string }) =>
      api<{ playbook_chapter: PlaybookChapter; notice: string }>(`/my/playbook/chapters/${id}`, { method: "PATCH", body: c }),
    onSuccess: () => void reread(),
  });
}

// Ordre, co-auteurs : le formulaire revient à jour, le reste se relit.
function useChapterAction<V>(id: number, call: (v: V) => Promise<{ playbook_chapter_edit: ChapterEditing; notice: string }>) {
  const client = useQueryClient();
  const reread = useReread();
  return useMutation({
    mutationFn: call,
    onSuccess: (r) => {
      client.setQueryData(chapterEditingKey(id), r.playbook_chapter_edit);
      void reread();
    },
  });
}

export const useMoveChapter = (id: number) =>
  useChapterAction(id, (direction: Direction) => api(`/my/playbook/chapters/${id}/move`, { method: "PATCH", body: { direction: direction } }));

export const useAddCoauthor = (id: number) =>
  useChapterAction(id, (userId: number) => api(`/my/playbook/chapters/${id}/coauthors`, { method: "POST", body: { user_id: userId } }));

export const useRemoveCoauthor = (id: number) =>
  useChapterAction(id, (userId: number) => api(`/my/playbook/chapters/${id}/coauthors/${userId}`, { method: "DELETE" }));

// La corbeille : l'élément n'existe plus ensuite ; sa requête est retirée.
function useDelete(path: string, key: readonly unknown[]) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ notice: string; lien: string }>(path, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: key });
      void client.invalidateQueries({ queryKey: PLAYBOOK });
    },
  });
}

export const useDeleteChapter = (id: number) => useDelete(`/my/playbook/chapters/${id}`, [...PLAYBOOK, "chapitre", id]);
export const useDeletePage = (id: number) => useDelete(`/my/playbook/pages/${id}`, playbookPageKey(id));

export function useNewPage(chapterId: number) {
  return useQuery<NewPage>({
    queryKey: ["playbook", "nouvelle-page", chapterId],
    queryFn: ({ signal }) => api<{ playbook_page_new: NewPage }>(`/my/playbook/chapters/${chapterId}/pages/new`, { signal }).then((r) => r.playbook_page_new),
    enabled: valid(chapterId),
  });
}

export function usePageEditing(id: number) {
  return useQuery<PageEditing>({
    queryKey: ["playbook", "edition-page", id],
    queryFn: ({ signal }) => api<{ playbook_page_edit: PageEditing }>(`/my/playbook/pages/${id}/edit`, { signal }).then((r) => r.playbook_page_edit),
    enabled: valid(id),
    // Le formulaire part de la page telle qu'elle était à l'ouverture.
    staleTime: Infinity,
  });
}

export function useCreatePage(chapterId: number) {
  const reread = useReread();
  return useMutation({
    mutationFn: (p: PageToWrite) => api<{ lien: string; notice: string }>(`/my/playbook/chapters/${chapterId}/pages`, { method: "POST", body: p }),
    onSuccess: () => void reread(),
  });
}

export function useEditPage(id: number) {
  const reread = useReread();
  return useMutation({
    mutationFn: (p: PageToWrite) => api<{ lien: string; notice: string }>(`/my/playbook/pages/${id}`, { method: "PATCH", body: p }),
    onSuccess: () => void reread(),
  });
}

// Monter ou descendre une page : le chapitre revient à jour.
export function useMovePage(chapterId: number) {
  const client = useQueryClient();
  const reread = useReread();
  return useMutation({
    mutationFn: (v: { id: number; direction: Direction }) =>
      api<{ playbook_chapter: PlaybookChapter; notice: string }>(`/my/playbook/pages/${v.id}/move`, { method: "PATCH", body: { direction: v.direction } }),
    onSuccess: (r) => {
      client.setQueryData([...PLAYBOOK, "chapitre", chapterId], r.playbook_chapter);
      void reread();
    },
  });
}

export function useTrash() {
  return useQuery<Trash>({
    queryKey: TRASH,
    queryFn: ({ signal }) => api<{ playbook_trash: Trash }>("/my/playbook/trash", { signal }).then((r) => r.playbook_trash),
  });
}

export function useRestore() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ playbook_trash: Trash; notice: string }>(`/my/playbook/trash/${id}/restore`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData(TRASH, r.playbook_trash);
      void client.invalidateQueries({ queryKey: PLAYBOOK, predicate: (q) => q.queryKey[1] !== "corbeille" });
    },
  });
}
