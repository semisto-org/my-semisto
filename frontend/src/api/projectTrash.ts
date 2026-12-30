import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La corbeille et les éléments archivés d'un projet :
//   GET /api/v1/my/projects/:id/trash et /archived (app/models/corbeille_du_projet.rb).
// Restaurer : POST /recordings/:id/restore, avec le hub du projet en X-Hub-Id.
// La v1 n'a pas de suppression définitive ici : la purge est automatique, après
// `retention_jours`.
// « Projets archivés » du hub : GET /api/v1/my/project_archives
// (app/models/archives_des_projets.rb). Désarchiver : PATCH /projects/:id.

export type DiscardedItem = { id: number; title: string; kind: string; trashed_at: string | null; kept: string | null };
export type ArchiveItem = { id: number; title: string; kind: string; archived_at: string | null; avec_parent: string | null };
type Project = { id: number; name: string; hub_id: number };

export type ProjectTrash = { projet: Project; retention_jours: number; tronque: boolean; elements: DiscardedItem[] };
export type ProjectArchives = { projet: Project; tronque: boolean; elements: ArchiveItem[] };

export function useProjectTrash(id: number) {
  return useQuery<ProjectTrash>({
    queryKey: ["project-trash", id],
    queryFn: ({ signal }) => api<{ project_trash: ProjectTrash }>(`/my/projects/${id}/trash`, { signal }).then((r) => r.project_trash),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

export function useProjectArchives(id: number) {
  return useQuery<ProjectArchives>({
    queryKey: ["project-archived", id],
    queryFn: ({ signal }) => api<{ project_archived: ProjectArchives }>(`/my/projects/${id}/archived`, { signal }).then((r) => r.project_archived),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

export function useRestore(id: number, hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (recordingId: number) => api(`/recordings/${recordingId}/restore`, { method: "POST", hubId }),
    onSuccess: () =>
      Promise.all([
        client.invalidateQueries({ queryKey: ["project-trash", id] }),
        client.invalidateQueries({ queryKey: ["project-archived", id] }),
        client.invalidateQueries({ queryKey: ["project-home", id] }),
      ]),
  });
}

export type ProjectRow = { id: number; name: string; dossier: string | null; pole_color: string; peut_desarchiver: boolean };
export type ArchivedProjects = {
  hub: { id: number; name: string };
  dossier: { id: number; name: string } | null;
  admin_du_hub: boolean;
  corbeille_jours: number;
  archives: ProjectRow[];
  corbeille: (ProjectRow & { trashed_at: string | null })[];
};

// `hubId` : le hub dont on veut les archives (X-Hub-Id), sinon le hub courant.
export function useArchivedProjects(folder: string | null, hubId: number | null = null) {
  return useQuery<ArchivedProjects>({
    queryKey: ["project-archives", folder, hubId],
    queryFn: ({ signal }) =>
      api<{ project_archives: ArchivedProjects }>(`/my/project_archives${folder ? `?folder_id=${encodeURIComponent(folder)}` : ""}`, { signal, hubId }).then(
        (r) => r.project_archives,
      ),
    retry: false,
  });
}

export function useUnarchive(hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api(`/projects/${id}`, { method: "PATCH", body: { status: "active" }, hubId }),
    onSuccess: () =>
      Promise.all([client.invalidateQueries({ queryKey: ["project-archives"] }), client.invalidateQueries({ queryKey: ["my-projects"] })]),
  });
}
