import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { DOCUMENTS_LISTS } from "./projectDocument";

// Les dossiers d'un coffre « Docs & fichiers », résolus dans le hub du projet :
//   · POST  /my/projects/:id/folders : créer dans un dossier ;
//   · PATCH /my/projects/:id/folders/:folderId : renommer ;
//   · GET   /my/projects/:id/folders/:folderId/destinations : où le déplacer ;
//   · PATCH /my/projects/:id/folders/:folderId/move : déplacer.
// La racine d'un coffre (l'outil lui-même) ne se renomme ni ne se déplace.

export type Folder = { id: number; title: string; parent_id: number | null };
export type Destinations = { folder: Folder; destinations: { id: number; title: string; plus_haut: boolean }[] };

export const newFolderLink = (projectId: number, folderId: number) => `/projects/${projectId}/documents/folders/new?folder=${folderId}`;
export const folderEditLink = (projectId: number, folderId: number) => `/projects/${projectId}/documents/folder/${folderId}/edit`;
const destinationsKey = (projectId: number, folderId: number) => ["project-folder-destinations", projectId, folderId] as const;

export function useFolderDestinations(projectId: number, folderId: number) {
  return useQuery<Destinations>({
    queryKey: destinationsKey(projectId, folderId),
    queryFn: ({ signal }) => api<Destinations>(`/my/projects/${projectId}/folders/${folderId}/destinations`, { signal }),
    enabled: Number.isInteger(projectId) && projectId > 0 && Number.isInteger(folderId) && folderId > 0,
    refetchOnWindowFocus: false,
  });
}

function useFolderAction<V>(projectId: number, call: (v: V) => Promise<{ folder: Folder }>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => Promise.all([["project-folder-destinations", projectId], ...DOCUMENTS_LISTS].map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useCreateFolder(projectId: number) {
  return useFolderAction(projectId, (d: { vaultId: number; title: string }) =>
    api<{ folder: Folder }>(`/my/projects/${projectId}/folders`, { method: "POST", body: { vault_id: d.vaultId, title: d.title } }),
  );
}

export function useRenameFolder(projectId: number, folderId: number) {
  return useFolderAction(projectId, (title: string) =>
    api<{ folder: Folder }>(`/my/projects/${projectId}/folders/${folderId}`, { method: "PATCH", body: { title } }),
  );
}

export function useMoveFolder(projectId: number, folderId: number) {
  return useFolderAction(projectId, (targetId: number) =>
    api<{ folder: Folder }>(`/my/projects/${projectId}/folders/${folderId}/move`, { method: "PATCH", body: { target_id: targetId } }),
  );
}
