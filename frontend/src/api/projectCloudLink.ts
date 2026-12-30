import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { DOCUMENTS_LISTS, type DocumentComposer } from "./projectDocument";
import type { RecordingThread, Person } from "./recordingThread";

// Les liens cloud d'un coffre « Docs & fichiers » (app/models/lien_cloud_du_projet.rb),
// résolus dans le hub du projet :
//   · GET   /my/projects/:id/cloud_links/new : le formulaire ;
//   · POST  /my/projects/:id/cloud_links : ajouter dans un dossier ;
//   · GET   /my/projects/:id/cloud_links/:linkId : la page ;
//   · PATCH /my/projects/:id/cloud_links/:linkId : modifier.

export type Service = { cle: string; libelle: string };

export type ProjectCloudLink = RecordingThread & {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  dossier: { id: number; title: string };
  lien: {
    id: number;
    title: string;
    status: string;
    auteur: Person | null;
    created_at: string;
    url: string;
    // L'adresse quand elle est web (http, https) : sinon, elle s'écrit sans lien.
    url_sure: string | null;
    service: string | null;
    service_effectif: string | null;
    service_libelle: string | null;
    notes_html: string | null;
  };
  edit: { notes_editable: boolean; notes_source_html: string | null; services: Service[] } | null;
};

export type CloudLinkComposer = DocumentComposer & { services: Service[] };

export const cloudLink = (projectId: number, linkId: number) => `/projects/${projectId}/documents/link/${linkId}`;
export const cloudNewLink = (projectId: number, folderId: number) => `/projects/${projectId}/documents/links/new?folder=${folderId}`;
export const projectCloudLinkKey = (projectId: number, linkId: number) => ["project-cloud-link", projectId, linkId] as const;

export function useProjectCloudLink(projectId: number, linkId: number) {
  return useQuery<ProjectCloudLink>({
    queryKey: projectCloudLinkKey(projectId, linkId),
    queryFn: ({ signal }) =>
      api<{ project_cloud_link: ProjectCloudLink }>(`/my/projects/${projectId}/cloud_links/${linkId}`, { signal }).then((r) => r.project_cloud_link),
    enabled: Number.isInteger(projectId) && projectId > 0 && Number.isInteger(linkId) && linkId > 0,
  });
}

export function useCloudLinkComposer(projectId: number, folderId: string | null) {
  return useQuery<CloudLinkComposer>({
    queryKey: ["project-cloud-link-composer", projectId, folderId],
    queryFn: ({ signal }) =>
      api<{ cloud_link_composer: CloudLinkComposer }>(
        `/my/projects/${projectId}/cloud_links/new${folderId ? `?vault_id=${encodeURIComponent(folderId)}` : ""}`,
        { signal },
      ).then((r) => r.cloud_link_composer),
    enabled: Number.isInteger(projectId) && projectId > 0,
    refetchOnWindowFocus: false,
  });
}

export type LinkFields = { url: string; title: string; service: string; notes?: string };

export type NewLink = LinkFields & { vaultId: number; notify: "subscribers" | "selected" | "none"; notifyUserIds: number[] };

export function useAddCloudLink(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: NewLink) =>
      api<{ cloud_link: { id: number } }>(`/my/projects/${projectId}/cloud_links`, {
        method: "POST",
        body: {
          vault_id: d.vaultId,
          url: d.url,
          title: d.title,
          service: d.service,
          notes: d.notes ?? "",
          notify: d.notify,
          notify_user_ids: d.notify === "selected" ? d.notifyUserIds : [],
        },
      }),
    onSuccess: () => Promise.all(DOCUMENTS_LISTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useEditCloudLink(projectId: number, linkId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: LinkFields) =>
      api<{ project_cloud_link: ProjectCloudLink }>(`/my/projects/${projectId}/cloud_links/${linkId}`, {
        method: "PATCH",
        body: { url: d.url, title: d.title, service: d.service, ...(d.notes === undefined ? {} : { notes: d.notes }) },
      }),
    onSuccess: (r) => client.setQueryData(projectCloudLinkKey(projectId, linkId), r.project_cloud_link),
    onSettled: () => Promise.all(DOCUMENTS_LISTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}
