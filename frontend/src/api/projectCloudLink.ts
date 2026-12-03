import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { LISTES_DOCUMENTS, type ComposeurDocument } from "./projectDocument";
import type { FilDuRecording, Personne } from "./recordingThread";

// Les liens cloud d'un coffre « Docs & fichiers » (app/models/lien_cloud_du_projet.rb),
// résolus dans le hub du projet :
//   · GET   /my/projects/:id/cloud_links/new : le formulaire ;
//   · POST  /my/projects/:id/cloud_links : ajouter dans un dossier ;
//   · GET   /my/projects/:id/cloud_links/:linkId : la page ;
//   · PATCH /my/projects/:id/cloud_links/:linkId : modifier.

export type Service = { cle: string; libelle: string };

export type LienCloudDuProjet = FilDuRecording & {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  dossier: { id: number; title: string };
  lien: {
    id: number;
    title: string;
    status: string;
    auteur: Personne | null;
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

export type ComposeurLienCloud = ComposeurDocument & { services: Service[] };

export const lienDuLienCloud = (projetId: number, linkId: number) => `/projets/${projetId}/documents/lien/${linkId}`;
export const lienNouveauLienCloud = (projetId: number, dossierId: number) => `/projets/${projetId}/documents/liens/nouveau?dossier=${dossierId}`;
export const projectCloudLinkKey = (projetId: number, linkId: number) => ["project-cloud-link", projetId, linkId] as const;

export function useLienCloudDuProjet(projetId: number, linkId: number) {
  return useQuery<LienCloudDuProjet>({
    queryKey: projectCloudLinkKey(projetId, linkId),
    queryFn: ({ signal }) =>
      api<{ project_cloud_link: LienCloudDuProjet }>(`/my/projects/${projetId}/cloud_links/${linkId}`, { signal }).then((r) => r.project_cloud_link),
    enabled: Number.isInteger(projetId) && projetId > 0 && Number.isInteger(linkId) && linkId > 0,
  });
}

export function useComposeurLienCloud(projetId: number, dossierId: string | null) {
  return useQuery<ComposeurLienCloud>({
    queryKey: ["project-cloud-link-composer", projetId, dossierId],
    queryFn: ({ signal }) =>
      api<{ cloud_link_composer: ComposeurLienCloud }>(
        `/my/projects/${projetId}/cloud_links/new${dossierId ? `?vault_id=${encodeURIComponent(dossierId)}` : ""}`,
        { signal },
      ).then((r) => r.cloud_link_composer),
    enabled: Number.isInteger(projetId) && projetId > 0,
    refetchOnWindowFocus: false,
  });
}

export type ChampsLien = { url: string; title: string; service: string; notes?: string };

export type NouveauLien = ChampsLien & { vaultId: number; notify: "subscribers" | "selected" | "none"; notifyUserIds: number[] };

export function useAjouterLienCloud(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: NouveauLien) =>
      api<{ cloud_link: { id: number } }>(`/my/projects/${projetId}/cloud_links`, {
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
    onSuccess: () => Promise.all(LISTES_DOCUMENTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useModifierLienCloud(projetId: number, linkId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: ChampsLien) =>
      api<{ project_cloud_link: LienCloudDuProjet }>(`/my/projects/${projetId}/cloud_links/${linkId}`, {
        method: "PATCH",
        body: { url: d.url, title: d.title, service: d.service, ...(d.notes === undefined ? {} : { notes: d.notes }) },
      }),
    onSuccess: (r) => client.setQueryData(projectCloudLinkKey(projetId, linkId), r.project_cloud_link),
    onSettled: () => Promise.all(LISTES_DOCUMENTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}
