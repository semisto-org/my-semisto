import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { RecordingThread } from "./recordingThread";
import { api, ApiError } from "./client";
import { sendFile } from "./directUpload";

export type LibraryItem = {
  id: number;
  title: string;
  type: string;
  created_at: string;
  updated_at: string;
  color?: string | null;
  restricted?: boolean;
  url?: string;
  service?: string | null;
  excerpt?: string;
  creator?: { id: number; name: string } | null;
  // Un dossier : ce qu'il contient (sous-dossiers visibles, autres éléments).
  contents?: { folders: number; files: number };
  // Un résultat de recherche : le dossier où il vit.
  folder?: { id: number; title: string; path: string[] };
  file?: {
    filename?: string;
    byte_size?: number;
    download_url?: string | null;
    content_type?: string;
    preview_url?: string | null;
    thumbnail_url?: string | null;
    url?: string;
  } | null;
};

export type Neighbour = { id: number; title: string; type: string };

export type DetailShared = RecordingThread & {
  id: number;
  title: string;
  writable: boolean;
  parent_id: number;
  // La fiche (le panneau « Détails ») : où il vit, qui l'a ajouté, qui le voit,
  // et ses voisins dans le dossier, dans l'ordre par nom.
  created_at?: string;
  creator?: { id: number; name: string } | null;
  folder?: { id: number; title: string; path: string[] };
  // Du dossier racine jusqu'au dossier de l'élément, chacun avec son id.
  breadcrumb?: { id: number; title: string }[];
  access?: { folder: { id: number; title: string }; groups: { id: number; name: string }[] } | null;
  previous?: Neighbour | null;
  next?: Neighbour | null;
  position?: { index: number; total: number } | null;
};

export type VersionFile = { id: number; filename: string; created_at: string; author: string | null; byte_size: number | null; download_url?: string | null };
// A .docx can become a PDF; the conversion runs in the background.
export type PdfConversion = { available: boolean; state: "pending" | "failed" | null };
export type DetailFile = DetailShared & { file: LibraryItem["file"]; versions?: VersionFile[]; pdf_conversion?: PdfConversion };

export type DetailDocument = DetailShared & {
  subject_id: number;
  body_html: string | null;
};

export type LibraryFolder = {
  id: number;
  title: string;
  root: boolean;
  writable: boolean;
  groups: { id: number; name: string }[];
  // Le plus proche ancêtre restreint : sa restriction vaut aussi ici.
  inherited_restriction?: { folder: { id: number; title: string }; groups: { id: number; name: string }[] } | null;
  breadcrumb: { id: number; title: string }[];
  // Le zip demandé sur ce dossier (« Télécharger » une sélection).
  archive?: { state: "preparing" } | { state: "ready"; url: string; filename: string; byte_size: number; created_at: string } | null;
  items: LibraryItem[];
};

const key = (id?: string | number) => [ "bibliotheque", id == null ? "racine" : String(id) ] as const;

export function useLibrary(folderId?: string) {
  return useQuery({
    queryKey: key(folderId),
    queryFn: ({ signal }) =>
      folderId
        ? api<{ bibliotheque: LibraryFolder }>(`/my/library/folders/${folderId}`, { signal }).then((r) => r.bibliotheque)
        : api<{ bibliotheque: LibraryFolder }>("/my/library", { signal }).then((r) => r.bibliotheque),
    // Un zip se prépare en arrière-plan : on relit le dossier jusqu'à ce qu'il soit prêt.
    refetchInterval: (q) => (q.state.data?.archive?.state === "preparing" ? 3000 : false),
  });
}

export function useCreateFolder() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { title: string; parent_id?: number | null; color?: string | null }) =>
      api<{ dossier: LibraryItem }>("/my/library/folders", { method: "POST", body: p }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useLibraryDocument(id?: string) {
  return useQuery({
    queryKey: [ "bibliotheque", "document", id ],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ document: DetailDocument }>(`/my/library/documents/${id}`, { signal }).then((r) => r.document),
  });
}

export function useUploadLibrary(id?: string) {
  return useQuery({
    queryKey: [ "bibliotheque", "upload", id ],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ upload: DetailFile }>(`/my/library/uploads/${id}`, { signal }).then((r) => r.upload),
    refetchInterval: (q) => (q.state.data?.pdf_conversion?.state === "pending" ? 2000 : false),
  });
}

export function useLibraryLink(id?: string) {
  return useQuery({
    queryKey: [ "bibliotheque", "lien", id ],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ cloud_link: DetailShared & { url: string; service: string | null; notes_html: string | null } }>(
        `/my/library/cloud_links/${id}`,
        { signal },
      ).then((r) => r.cloud_link),
  });
}

export function useCreateDocument() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { parent_id: number; title: string; body?: string }) =>
      api<{ document: { id: number } }>("/my/library/documents", { method: "POST", body: p }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useCreateLink() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { parent_id: number; url: string; title?: string }) =>
      api<{ cloud_link: LibraryItem }>("/my/library/cloud_links", { method: "POST", body: p }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useImportInLibrary() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { recording_id: number; parent_id: number }) =>
      api<{ item: LibraryItem }>("/my/library/import", { method: "POST", body: p }),
    // L'élément quitte le coffre du projet : la Bibliothèque et le projet se relisent.
    onSuccess: () => qc.invalidateQueries(),
  });
}

// Le serveur prend 50 fichiers par appel : au-delà, on pose par lots.
const BATCH = 50;

export function useDropLibraryFiles() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: async ({ parentId, hubId, fichiers: files, progres: progress }: { parentId: number; hubId: number; fichiers: File[]; progres?: (fraction: number) => void }) => {
      const sent: { signedId: string; nom: string }[] = [];
      const failures: { nom: string; code: string }[] = [];
      for (const [i, f] of files.entries()) {
        try {
          sent.push({
            signedId: await sendFile(f, { hubId, usage: "project_upload", progres: (x) => progress?.((i + x) / files.length) }),
            nom: f.name,
          });
        } catch (e) {
          failures.push({ nom: f.name, code: e instanceof ApiError ? e.code : "upload_failed" });
        }
      }
      const set: LibraryItem[] = [];
      for (let i = 0; i < sent.length; i += BATCH) {
        const batch = sent.slice(i, i + BATCH);
        try {
          const r = await api<{ uploads: LibraryItem[]; failures: { signed_id: string; code: string }[] }>(
            "/my/library/uploads",
            { method: "POST", hubId, body: { parent_id: parentId, signed_ids: batch.map((e) => e.signedId) } },
          );
          set.push(...r.uploads);
          failures.push(...r.failures.map((f) => ({ nom: batch.find((x) => x.signedId === f.signed_id)?.nom ?? "Un fichier", code: f.code })));
        } catch (e) {
          failures.push(...batch.map((x) => ({ nom: x.nom, code: e instanceof ApiError ? e.code : "upload_failed" })));
        }
      }
      return { poses: set, echecs: failures };
    },
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

// Tous les dossiers où ranger (ceux que la personne voit), à plat, dans l'ordre de l'arbre.
export type FolderOrFile = {
  id: number;
  title: string;
  path: string[];
  root: boolean;
  restricted: boolean;
  parent_id?: number | null;
  files_count?: number;
};

export function useFoldersOrFile(active = true) {
  return useQuery({
    queryKey: [ "bibliotheque", "arbre" ],
    enabled: active,
    queryFn: ({ signal }) => api<{ folders: FolderOrFile[] }>("/my/library/folders", { signal }).then((r) => r.folders),
  });
}

// Chercher par nom dans un dossier et ses sous-dossiers (deux lettres au moins).
export function useLibrarySearch(term: string, folderId?: number) {
  const q = term.trim();
  return useQuery({
    queryKey: [ "bibliotheque", "recherche", folderId ?? "racine", q ],
    enabled: q.length >= 2,
    queryFn: ({ signal }) => {
      const params = new URLSearchParams({ q });
      if (folderId) params.set("folder_id", String(folderId));
      return api<{ items: LibraryItem[] }>(`/my/library/search?${params}`, { signal }).then((r) => r.items);
    },
  });
}

export type HubGroup = { id: number; name: string; members_count: number; member: boolean };

export function useLibraryGroups(active = true) {
  return useQuery({
    queryKey: [ "bibliotheque", "groupes" ],
    enabled: active,
    queryFn: ({ signal }) => api<{ groups: HubGroup[] }>("/my/library/groups", { signal }).then((r) => r.groups),
  });
}

export function useFolderAccess() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { id: number; group_ids: number[] }) =>
      api<{ bibliotheque: LibraryFolder }>(`/my/library/folders/${p.id}`, { method: "PATCH", body: { group_ids: p.group_ids } }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

// Le libellé d'un dossier dans une liste de choix : « Bibliothèque › Gouvernance › PV ».
export const folderPath = (d: FolderOrFile) => [ ...d.path, d.title ].join(" › ");

// Où ouvrir, dans la Bibliothèque, un élément qui vient d'y être rangé.
export function linkInLibrary(item: Pick<LibraryItem, "id" | "type">): string {
  switch (item.type) {
    case "vault":
      return `/library/folders/${item.id}`;
    case "document":
      return `/library/documents/${item.id}`;
    case "upload":
      return `/library/files/${item.id}`;
    default:
      return `/library/links/${item.id}`;
  }
}

// Les gestes sur une sélection (menu ⋯ d'un élément, barre de sélection,
// glisser sur l'arbre). Le serveur relit chaque élément : ce que la personne ne
// voit pas ou ne peut pas modifier n'est jamais touché.
export function useRenameItem() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: ({ id, title }: { id: number; title: string }) =>
      api<{ item: LibraryItem }>(`/my/library/items/${id}`, { method: "PATCH", body: { title } }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export type MoveResult = { moved: LibraryItem[]; failures: { id: number; code: string }[]; folder: { id: number; title: string } };

export function useMoveItems() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: ({ ids, folderId }: { ids: number[]; folderId: number }) =>
      api<MoveResult>("/my/library/move", { method: "POST", body: { ids, folder_id: folderId } }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useDiscardItems() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (ids: number[]) => api<{ trashed: number[] }>("/my/library/trash", { method: "POST", body: { ids } }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useArchiveSelection() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: ({ folderId, ids }: { folderId: number; ids: number[] }) =>
      api<{ count: number }>(`/my/library/folders/${folderId}/archive`, { method: "POST", body: { ids } }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

// « Nouvelle version » d'un fichier : l'ancien reste dans l'historique.
export function useNewVersion() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, hubId, fichier: file, progres: progress }: { id: number; hubId: number; fichier: File; progres?: (x: number) => void }) => {
      const signedId = await sendFile(file, { hubId, usage: "project_upload", progres: progress });
      return api<{ upload: DetailFile }>(`/my/library/uploads/${id}/version`, { method: "POST", hubId, body: { signed_id: signedId } });
    },
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

// The PDF takes the .docx's place; the file is read again until it is there.
export function useConvertToPdf() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ upload: DetailFile }>(`/my/library/uploads/${id}/convert_to_pdf`, { method: "POST" }),
    onSuccess: ({ upload }) => qc.setQueryData([ "bibliotheque", "upload", String(upload.id) ], upload),
  });
}

// La corbeille de la Bibliothèque.
export type DiscardedItem = LibraryItem & { trashed_at: string | null };

export function useLibraryTrash() {
  return useQuery({
    queryKey: [ "bibliotheque", "corbeille" ],
    queryFn: ({ signal }) => api<{ items: DiscardedItem[] }>("/my/library/trash", { signal }).then((r) => r.items),
  });
}

export function useRenderItems() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (ids: number[]) => api<{ restored: LibraryItem[] }>("/my/library/restore", { method: "POST", body: { ids } }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function usePurgeItems() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (what: { ids: number[] } | { all: true }) => api<{ purged: number[] }>("/my/library/purge", { method: "POST", body: what }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}
