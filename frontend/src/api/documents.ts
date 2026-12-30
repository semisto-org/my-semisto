import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// L'onglet Documents d'un projet : le coffre « Docs & fichiers » v1, lu par
// les endpoints existants, sans rien de neuf côté serveur.
//   · GET /projects/:id (hub du projet en X-Hub-Id) : ses outils, dont la
//     racine de chaque coffre, et `writable` (la garde d'écriture du modèle) ;
//   · GET /vaults/:id : le dossier affiché, ses sous-dossiers et ses éléments,
//     dans l'ordre « par type » de la v1 (VaultOrdering::DEFAULT) ;
//   · GET /recordings/:id : un parent, pour remonter le fil d'Ariane jusqu'à
//     la racine d'un coffre DE CE PROJET (sinon le dossier est introuvable) ;
//   · GET /drafts : mes brouillons du hub, pour « Continuer la rédaction… ».
// Le hub du projet vient de la liste des projets (useMesProjets("tous")).

export type FileItem = { filename: string; content_type: string | null; byte_size: number };

type Shared = {
  id: number;
  title: string;
  bucket_id: number;
  parent_id: number | null;
  position: number | null;
  created_at: string;
  updated_at: string;
};

export type VaultItem = Shared &
  (
    | { recordable_type: "Document" }
    | { recordable_type: "Upload"; file: FileItem | null; caption: string | null }
    | { recordable_type: "CloudLink"; cloud_link: { url: string | null; service: string | null } }
  );

export type Folder = Shared & { recordable_type: "Vault" };

export type FolderContent = Folder & { folders: Folder[]; items: VaultItem[] };

// Ce que l'écran lit de MOI sur le dossier : « garder les dossiers ouverts »,
// les sous-dossiers que j'ai ouverts, et le zip du dossier.
export type ArchiveFolder = {
  state: "none" | "preparing" | "ready" | "missing";
  file: { filename: string; byte_size: number; download_url: string | null } | null;
};
export type ReaderView = { keep_folders_open: boolean; open_folder_ids: number[]; archive: ArchiveFolder };

export type FolderReading = { vault: FolderContent; truncated: boolean; view?: ReaderView };

// Un maillon du fil d'Ariane, tel que le rend GET /recordings/:id.
export type Crumb = Shared & { recordable_type: string };

export type ProjectTool = { id: number; kind: string; name: string; enabled: boolean; root_recording_id: number | null };

export type ProjectRecord = { id: number; name: string; status: string; writable: boolean; tools: ProjectTool[] };

export type Draft = {
  id: number;
  kind: string;
  title: string | null;
  body: string;
  publish_at: string | null;
  scheduled: boolean;
  destination_id: number | null;
};

export function useProjectRecord(id: number, hubId: number | null) {
  return useQuery<ProjectRecord>({
    queryKey: ["projet", id, hubId],
    queryFn: ({ signal }) => api<{ project: ProjectRecord }>(`/projects/${id}`, { signal, hubId }).then((r) => r.project),
    enabled: hubId !== null,
  });
}

export function useFolder(id: number | null, hubId: number | null, query = false) {
  return useQuery<FolderReading>({
    queryKey: ["coffre-dossier", id, hubId],
    queryFn: ({ signal }) => api<FolderReading>(`/vaults/${id}`, { signal, hubId }),
    enabled: id !== null && hubId !== null,
    // Le zip se prépare en arrière-plan : on relit tant qu'il n'est pas prêt.
    refetchInterval: (q) => (query && q.state.data?.view?.archive.state === "preparing" ? 4000 : false),
  });
}

// Ouvrir ou replier un sous-dossier en place, pour moi seul (PATCH
// /vaults/:id/expansion). Replier alors que « garder les dossiers ouverts » est
// actif fige les autres dossiers et éteint le réglage : on relit donc le parent.
export function useExpansionFolder(hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { id: number; ouvert: boolean }) =>
      api<void>(`/vaults/${v.id}/expansion`, { method: "PATCH", hubId, body: { open: v.ouvert } }),
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// « Garder les dossiers ouverts » : une préférence personnelle.
export function useKeepOpen(hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (keep: boolean) =>
      api<{ keep_folders_open: boolean }>("/vault_folders/keep_open", { method: "PATCH", hubId, body: { keep_open: keep } }),
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// Les gestes groupés sur une sélection (v1 `vault_items#bulk`, ISC-154) :
// POST /vaults/:id/bulk { bulk_action, ids, target_folder_id, title, color }.
// « Télécharger » (le zip) a son propre geste : `useArchiveSelection`.
export type GroupAction = "move" | "copy" | "rename" | "color" | "archive" | "trash";
export type VaultBatch = { vaultId: number; hubId: number; action: GroupAction; ids: number[]; cible?: number | null; titre?: string; couleur?: string | null };

export function useGroupAction() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (l: VaultBatch) =>
      api<{ bulk_action: GroupAction; count: number }>(`/vaults/${l.vaultId}/bulk`, {
        method: "POST",
        hubId: l.hubId,
        body: {
          bulk_action: l.action,
          ids: l.ids,
          ...(l.cible ? { target_folder_id: l.cible } : {}),
          ...(l.titre !== undefined ? { title: l.titre } : {}),
          ...(l.action === "color" ? { color: l.couleur ?? null } : {}),
        },
      }),
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// « Télécharger en zip » sur une sélection (v1 `bulk_action=download`) :
// POST /my/projects/:id/vaults/:id/archive { ids }. L'archive se prépare en
// arrière-plan ; son lien signé se lit ensuite dans `view.archive` du dossier
// (relu tant qu'elle se prépare). Demande le droit d'écrire (403 read_only_project pour un lecteur).
export function useArchiveSelection(projectId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (l: { vaultId: number; ids: number[] }) =>
      api<{ bulk_action: "download"; count: number; archive: { state: "preparing" } }>(`/my/projects/${projectId}/vaults/${l.vaultId}/archive`, {
        method: "POST",
        body: { ids: l.ids },
      }),
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// « Rangés à la main » (v1 `reorder_vault_path`) : PATCH /vaults/:id/reorder
// { ids } dans l'ordre voulu, tous types mêlés. L'ordre est posé tout de suite
// dans la lecture du dossier (les positions suivent), et revient en arrière si
// le serveur refuse.
export type Filing = { vaultId: number; hubId: number; ids: number[] };

export function useFileVault() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (r: Filing) => api<void>(`/vaults/${r.vaultId}/reorder`, { method: "PATCH", hubId: r.hubId, body: { ids: r.ids } }),
    onMutate: async (r) => {
      const key = ["coffre-dossier", r.vaultId, r.hubId];
      await client.cancelQueries({ queryKey: key });
      const before = client.getQueryData<FolderReading>(key);
      if (before) {
        const rank = (id: number) => r.ids.indexOf(id);
        const set = <T extends { id: number; position: number | null }>(x: T): T => (rank(x.id) >= 0 ? { ...x, position: rank(x.id) } : x);
        client.setQueryData<FolderReading>(key, { ...before, vault: { ...before.vault, folders: before.vault.folders.map(set), items: before.vault.items.map(set) } });
      }
      return { avant: before, cle: key };
    },
    onError: (_e, _r, context) => {
      if (context?.avant) client.setQueryData(context.cle, context.avant);
    },
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// Les dossiers au-dessus de `depart`, de la racine jusqu'à son parent, à
// condition que la remontée atteigne la racine d'un coffre de CE projet en
// ne traversant que des dossiers de ce projet. Sinon null.
export async function surface(
  departure: Crumb,
  roots: number[],
  projectId: number,
  read: (id: number) => Promise<Crumb>,
): Promise<{ racine: number; ancetres: Crumb[] } | null> {
  const ancestors: Crumb[] = [];
  let link = departure;
  for (let i = 0; i < 50; i++) {
    if (link.recordable_type !== "Vault" || link.bucket_id !== projectId) return null;
    if (roots.includes(link.id)) return { racine: link.id, ancetres: ancestors.reverse() };
    if (link.parent_id === null) return null;
    link = await read(link.parent_id);
    ancestors.push(link);
  }
  return null;
}

export function useBreadcrumb(departure: Crumb | null, roots: number[], projectId: number, hubId: number | null) {
  return useQuery({
    queryKey: ["coffre-fil", departure?.id, departure?.parent_id, roots, projectId, hubId],
    queryFn: ({ signal }) =>
      surface(departure as Crumb, roots, projectId, (id) =>
        api<{ recording: Crumb }>(`/recordings/${id}`, { signal, hubId }).then((r) => r.recording),
      ),
    enabled: departure !== null && hubId !== null && roots.length > 0,
  });
}

export function useDrafts(hubId: number | null) {
  return useQuery<Draft[]>({
    queryKey: ["brouillons", hubId],
    queryFn: ({ signal }) => api<{ drafts: Draft[] }>("/drafts", { signal, hubId }).then((r) => r.drafts),
    enabled: hubId !== null,
  });
}
