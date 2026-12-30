import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Project } from "./myProjects";

// Les dossiers de projets, d'après `folders#show` et la rangée « Dossiers » de la
// v1 (app/models/dossiers_des_projets.rb).
//   · GET /my/folders       la rangée de chacun de mes hubs (jamais un dossier dont
//                           on ne voit aucun projet) ;
//   · GET /my/folders/:id   la page d'un dossier, dans le hub choisi (X-Hub-Id) ;
//   · POST|PATCH|DELETE /folders[/:id]   créer, renommer, supprimer (les projets
//     d'un dossier supprimé en sortent, ils ne sont pas supprimés) ;
//   · PATCH /projects/:id/filing { folder_id }  ranger un projet (ou l'en sortir :
//     folder_id vide), la porte de la v1 (glisser-déposer de l'accueil), ouverte à
//     tout membre qui voit le projet ; `PATCH /projects/:id { folder_id }` reste
//     réservé aux admins.
// Les dossiers s'affichent alphabétiquement côté client (locale fr) ; pas de réordonnancement manuel.

export type RowFolder = { id: number; hub_id: number; name: string; icon: string | null; color: string; projets_total: number };

export type FolderActivity = {
  id: number;
  acteur: string | null;
  texte: string;
  contexte: string | null;
  le: string;
  lien: { app: string } | { v1: string } | null;
};

export type FolderPage = {
  dossier: RowFolder;
  hub: { id: number; name: string };
  projets: Project[];
  activite: FolderActivity[];
  archives_total: number;
};

const base = ["project-folders"] as const;

export function useMyFolders() {
  return useQuery<RowFolder[]>({
    queryKey: [...base, "rangee"],
    queryFn: ({ signal }) => api<{ my_folders: { dossiers: RowFolder[] } }>("/my/folders", { signal }).then((r) => r.my_folders.dossiers),
    retry: false,
  });
}

export function useFolder(id: number, hubId: number | null) {
  return useQuery<FolderPage>({
    queryKey: [...base, "page", id, hubId],
    queryFn: ({ signal }) => api<{ my_folder: FolderPage }>(`/my/folders/${id}`, { signal, hubId }).then((r) => r.my_folder),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

// Tout ce qui touche un dossier relit la rangée, les pages de dossier et la liste des projets.
function useReread() {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: base }),
      client.invalidateQueries({ queryKey: ["my-projects"] }),
      client.invalidateQueries({ queryKey: ["project-archives"] }),
    ]);
}

export type FolderFields = { name: string; color?: string; icon?: string };

export function useCreateFolder() {
  const reread = useReread();
  return useMutation({
    mutationFn: ({ hubId, ...fields }: FolderFields & { hubId: number }) =>
      api<{ folder: { id: number; name: string } }>("/folders", { method: "POST", body: fields, hubId }).then((r) => r.folder),
    onSuccess: reread,
  });
}

export function useEditFolder(id: number, hubId: number) {
  const reread = useReread();
  return useMutation({
    mutationFn: (fields: FolderFields) => api(`/folders/${id}`, { method: "PATCH", body: fields, hubId }),
    onSuccess: reread,
  });
}

export function useDeleteFolder(id: number, hubId: number) {
  const client = useQueryClient();
  const reread = useReread();
  return useMutation({
    mutationFn: () => api(`/folders/${id}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      // La page du dossier supprimé n'existe plus : la relire répondrait 404.
      client.removeQueries({ queryKey: [...base, "page", id] });
      return reread();
    },
  });
}

// Ranger un projet dans un dossier du même hub, ou l'en sortir (`folderId` null).
export function useFile() {
  const reread = useReread();
  return useMutation({
    mutationFn: (r: { projetId: number; hubId: number; dossierId: number | null }) =>
      api(`/projects/${r.projetId}/filing`, { method: "PATCH", body: { folder_id: r.dossierId ?? "" }, hubId: r.hubId }),
    onSuccess: reread,
  });
}
