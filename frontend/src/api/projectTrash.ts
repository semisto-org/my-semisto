import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La corbeille et les éléments archivés d'un projet :
//   GET /api/v1/my/projects/:id/trash et /archived (app/models/corbeille_du_projet.rb).
// Restaurer : POST /recordings/:id/restore, avec le hub du projet en X-Hub-Id.
// La v1 n'a pas de suppression définitive ici : la purge est automatique, après
// `retention_jours`.
// « Projets archivés » du hub : GET /api/v1/my/project_archives
// (app/models/archives_des_projets.rb). Désarchiver : PATCH /projects/:id.

export type ElementJete = { id: number; title: string; kind: string; trashed_at: string | null; kept: string | null };
export type ElementArchive = { id: number; title: string; kind: string; archived_at: string | null; avec_parent: string | null };
type Projet = { id: number; name: string; hub_id: number };

export type CorbeilleDuProjet = { projet: Projet; retention_jours: number; tronque: boolean; elements: ElementJete[] };
export type ArchivesDuProjet = { projet: Projet; tronque: boolean; elements: ElementArchive[] };

export function useCorbeilleDuProjet(id: number) {
  return useQuery<CorbeilleDuProjet>({
    queryKey: ["project-trash", id],
    queryFn: ({ signal }) => api<{ project_trash: CorbeilleDuProjet }>(`/my/projects/${id}/trash`, { signal }).then((r) => r.project_trash),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

export function useArchivesDuProjet(id: number) {
  return useQuery<ArchivesDuProjet>({
    queryKey: ["project-archived", id],
    queryFn: ({ signal }) => api<{ project_archived: ArchivesDuProjet }>(`/my/projects/${id}/archived`, { signal }).then((r) => r.project_archived),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

export function useRestaurer(id: number, hubId: number) {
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

export type LigneProjet = { id: number; name: string; dossier: string | null; pole_color: string; peut_desarchiver: boolean };
export type ArchivesDesProjets = {
  hub: { id: number; name: string };
  dossier: { id: number; name: string } | null;
  admin_du_hub: boolean;
  corbeille_jours: number;
  archives: LigneProjet[];
  corbeille: (LigneProjet & { trashed_at: string | null })[];
};

// `hubId` : le hub dont on veut les archives (X-Hub-Id), sinon le hub courant.
export function useArchivesDesProjets(dossier: string | null, hubId: number | null = null) {
  return useQuery<ArchivesDesProjets>({
    queryKey: ["project-archives", dossier, hubId],
    queryFn: ({ signal }) =>
      api<{ project_archives: ArchivesDesProjets }>(`/my/project_archives${dossier ? `?folder_id=${encodeURIComponent(dossier)}` : ""}`, { signal, hubId }).then(
        (r) => r.project_archives,
      ),
    retry: false,
  });
}

export function useDesarchiver(hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api(`/projects/${id}`, { method: "PATCH", body: { status: "active" }, hubId }),
    onSuccess: () =>
      Promise.all([client.invalidateQueries({ queryKey: ["project-archives"] }), client.invalidateQueries({ queryKey: ["my-projects"] })]),
  });
}
