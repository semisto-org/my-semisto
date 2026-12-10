import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";
import { envoyerFichier, TAILLE_MAX_FICHIER_PROJET } from "./envoiDirect";
import { LISTES_DOCUMENTS } from "./projectDocument";
import type { FilDuRecording, Personne } from "./recordingThread";

// Les fichiers d'un coffre « Docs & fichiers » (app/models/fichier_du_projet.rb),
// résolus dans le hub du projet :
//   · GET   /my/projects/:id/uploads/:uploadId : la page ;
//   · PATCH /my/projects/:id/uploads/:uploadId : renommer, légender, annoter ;
//   · POST  /my/projects/:id/uploads/:uploadId/replace : nouvelle version ;
//   · POST  /my/projects/:id/uploads : déposer dans un dossier.
// Les octets partent par l'envoi direct (POST /direct_uploads, dans le hub du
// projet) ; seuls les `signed_id` passent ici.

export type FichierSigne = {
  filename: string;
  content_type: string;
  byte_size: number;
  checksum: string;
  download_url: string | null;
  preview_url?: string | null;
  expires_at: string;
};

export type FichierDuProjet = FilDuRecording & {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  dossier: { id: number; title: string };
  fichier: {
    id: number;
    title: string;
    status: string;
    auteur: Personne | null;
    created_at: string;
    caption: string | null;
    notes_html: string | null;
    file: FichierSigne | null;
    transcribable: boolean;
  };
  versions: { id: number; filename: string | null; auteur: Personne | null; created_at: string; file: FichierSigne | null }[];
  voisins: { precedent: { id: number; title: string } | null; suivant: { id: number; title: string } | null };
  edit: { notes_editable: boolean; notes_source_html: string | null } | null;
};

export const lienDuFichier = (projetId: number, uploadId: number) => `/projets/${projetId}/documents/fichier/${uploadId}`;
export const lienEnvoyerFichiers = (projetId: number, dossierId: number) => `/projets/${projetId}/documents/fichiers/nouveau?dossier=${dossierId}`;
export const projectUploadKey = (projetId: number, uploadId: number) => ["project-upload", projetId, uploadId] as const;

// Le plafond de la v1 (5 Go), par l'envoi direct `project_upload` réservé à l'équipe.
export { TAILLE_MAX_FICHIER_PROJET };
export type EtapeEnvoi = "empreinte" | "envoi";

export function useFichierDuProjet(projetId: number, uploadId: number) {
  return useQuery<FichierDuProjet>({
    queryKey: projectUploadKey(projetId, uploadId),
    queryFn: ({ signal }) => api<{ project_upload: FichierDuProjet }>(`/my/projects/${projetId}/uploads/${uploadId}`, { signal }).then((r) => r.project_upload),
    enabled: Number.isInteger(projetId) && projetId > 0 && Number.isInteger(uploadId) && uploadId > 0,
  });
}

function usePageDuFichier<V>(projetId: number, uploadId: number, appel: (v: V) => Promise<{ project_upload: FichierDuProjet }>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSuccess: (r) => client.setQueryData(projectUploadKey(projetId, uploadId), r.project_upload),
    onSettled: () => Promise.all(LISTES_DOCUMENTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useModifierFichier(projetId: number, uploadId: number) {
  return usePageDuFichier(projetId, uploadId, (d: { title: string; caption: string; notes?: string }) =>
    api<{ project_upload: FichierDuProjet }>(`/my/projects/${projetId}/uploads/${uploadId}`, {
      method: "PATCH",
      body: { title: d.title, caption: d.caption, ...(d.notes === undefined ? {} : { notes: d.notes }) },
    }),
  );
}

export function useRemplacerFichier(projetId: number, uploadId: number) {
  return usePageDuFichier(projetId, uploadId, async (d: { fichier: File; hubId: number; progres?: (f: number) => void; etape?: (e: EtapeEnvoi) => void; signal?: AbortSignal }) => {
    const signedId = await envoyerFichier(d.fichier, { hubId: d.hubId, progres: d.progres, etape: d.etape, signal: d.signal, usage: "project_upload" });
    return api<{ project_upload: FichierDuProjet }>(`/my/projects/${projetId}/uploads/${uploadId}/replace`, {
      method: "POST",
      body: { signed_id: signedId },
    });
  });
}

export type Depot = {
  vaultId: number;
  hubId: number;
  fichiers: File[];
  caption: string;
  progres?: (index: number, fraction: number) => void;
  etape?: (index: number, etape: EtapeEnvoi) => void;
  // Annuler l'envoi : rien n'est posé dans le dossier (les octets déjà partis ne s'attachent à rien).
  signal?: AbortSignal;
};
export type ResultatDepot = { poses: { id: number; title: string }[]; echecs: { nom: string; code: string }[] };

// Chaque fichier part seul : un fichier trop lourd ou une coupure n'empêche pas
// les autres d'arriver (#815). Le serveur dit ensuite lesquels il a posés.
export function useDeposerFichiers(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({ vaultId, hubId, fichiers, caption, progres, etape, signal }: Depot): Promise<ResultatDepot> => {
      const envoyes: { signedId: string; nom: string }[] = [];
      const echecs: ResultatDepot["echecs"] = [];
      for (const [i, f] of fichiers.entries()) {
        try {
          envoyes.push({
            signedId: await envoyerFichier(f, { hubId, signal, usage: "project_upload", progres: (x) => progres?.(i, x), etape: (t) => etape?.(i, t) }),
            nom: f.name,
          });
        } catch (e) {
          if (signal?.aborted) throw new DOMException("Envoi annulé", "AbortError");
          echecs.push({ nom: f.name, code: e instanceof ApiError ? e.code : "upload_failed" });
        }
      }
      if (envoyes.length === 0) return { poses: [], echecs };
      try {
        const r = await api<{ uploads: { id: number; title: string }[]; failures: { signed_id: string; code: string }[] }>(`/my/projects/${projetId}/uploads`, {
          method: "POST",
          body: { vault_id: vaultId, signed_ids: envoyes.map((e) => e.signedId), caption },
        });
        const nomDe = (id: string) => envoyes.find((x) => x.signedId === id)?.nom ?? "Un fichier";
        return { poses: r.uploads, echecs: [...echecs, ...r.failures.map((f) => ({ nom: nomDe(f.signed_id), code: f.code }))] };
      } catch (e) {
        // Aucun fichier posé : le corps dit pourquoi, fichier par fichier.
        if (e instanceof ApiError && e.code === "no_file_added") {
          const refus = (e.details.failures ?? []) as { signed_id: string; code: string }[];
          const raison = (id: string) => refus.find((f) => f.signed_id === id)?.code ?? "upload_failed";
          return { poses: [], echecs: [...echecs, ...envoyes.map((x) => ({ nom: x.nom, code: raison(x.signedId) }))] };
        }
        throw e;
      }
    },
    onSettled: () => Promise.all(LISTES_DOCUMENTS.map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}
