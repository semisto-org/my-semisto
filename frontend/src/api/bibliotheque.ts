import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";
import { envoyerFichier } from "./envoiDirect";

export type ItemBibliotheque = {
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
  file?: {
    filename?: string;
    content_type?: string;
    preview_url?: string | null;
    thumbnail_url?: string | null;
    url?: string;
  } | null;
};

export type CommentaireBibliotheque = {
  id: number;
  auteur: { name: string } | null;
  body_html: string | null;
  created_at: string;
};

export type DetailCommun = {
  id: number;
  title: string;
  writable: boolean;
  parent_id: number;
  comments_closed: boolean;
  commentaires?: CommentaireBibliotheque[];
  commentaires_clos?: boolean;
};

export type DetailDocument = DetailCommun & {
  subject_id: number;
  body_html: string | null;
};

export type DossierBibliotheque = {
  id: number;
  title: string;
  root: boolean;
  writable: boolean;
  groups: { id: number; name: string }[];
  breadcrumb: { id: number; title: string }[];
  items: ItemBibliotheque[];
};

const cle = (id?: string | number) => [ "bibliotheque", id == null ? "racine" : String(id) ] as const;

export function useBibliotheque(dossierId?: string) {
  return useQuery({
    queryKey: cle(dossierId),
    queryFn: ({ signal }) =>
      dossierId
        ? api<{ bibliotheque: DossierBibliotheque }>(`/my/bibliotheque/dossiers/${dossierId}`, { signal }).then((r) => r.bibliotheque)
        : api<{ bibliotheque: DossierBibliotheque }>("/my/bibliotheque", { signal }).then((r) => r.bibliotheque),
  });
}

export function useCreerDossier() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { title: string; parent_id?: number | null; color?: string | null }) =>
      api<{ dossier: ItemBibliotheque }>("/my/bibliotheque/dossiers", { method: "POST", body: p }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useDocumentBibliotheque(id?: string) {
  return useQuery({
    queryKey: [ "bibliotheque", "document", id ],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ document: DetailDocument }>(`/my/bibliotheque/documents/${id}`, { signal }).then((r) => r.document),
  });
}

export function useUploadBibliotheque(id?: string) {
  return useQuery({
    queryKey: [ "bibliotheque", "upload", id ],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ upload: DetailCommun & { file: ItemBibliotheque["file"] } }>(`/my/bibliotheque/uploads/${id}`, { signal }).then((r) => r.upload),
  });
}

export function useLienBibliotheque(id?: string) {
  return useQuery({
    queryKey: [ "bibliotheque", "lien", id ],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ cloud_link: DetailCommun & { url: string; service: string | null; notes_html: string | null } }>(
        `/my/bibliotheque/cloud_links/${id}`,
        { signal },
      ).then((r) => r.cloud_link),
  });
}

export function useCreerDocument() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { parent_id: number; title: string; body?: string }) =>
      api<{ document: { id: number } }>("/my/bibliotheque/documents", { method: "POST", body: p }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useCreerLien() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { parent_id: number; url: string; title?: string }) =>
      api<{ cloud_link: ItemBibliotheque }>("/my/bibliotheque/cloud_links", { method: "POST", body: p }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useImporterDansBibliotheque() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: (p: { recording_id: number; parent_id: number }) =>
      api<{ item: ItemBibliotheque }>("/my/bibliotheque/importer", { method: "POST", body: p }),
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}

export function useDeposerFichiersBibliotheque() {
  const qc = useQueryClient();
  return useMutation({
    mutationFn: async ({ parentId, hubId, fichiers }: { parentId: number; hubId: number; fichiers: File[] }) => {
      const envoyes: { signedId: string; nom: string }[] = [];
      const echecs: { nom: string; code: string }[] = [];
      for (const f of fichiers) {
        try {
          envoyes.push({
            signedId: await envoyerFichier(f, { hubId, usage: "project_upload" }),
            nom: f.name,
          });
        } catch (e) {
          echecs.push({ nom: f.name, code: e instanceof ApiError ? e.code : "upload_failed" });
        }
      }
      if (envoyes.length === 0) return { poses: [] as ItemBibliotheque[], echecs };
      const r = await api<{ uploads: ItemBibliotheque[]; failures: { signed_id: string; code: string }[] }>(
        "/my/bibliotheque/uploads",
        { method: "POST", body: { parent_id: parentId, signed_ids: envoyes.map((e) => e.signedId) } },
      );
      const nomDe = (id: string) => envoyes.find((x) => x.signedId === id)?.nom ?? "Un fichier";
      return {
        poses: r.uploads,
        echecs: [ ...echecs, ...r.failures.map((f) => ({ nom: nomDe(f.signed_id), code: f.code })) ],
      };
    },
    onSuccess: () => qc.invalidateQueries({ queryKey: [ "bibliotheque" ] }),
  });
}
