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

export type Fichier = { filename: string; content_type: string | null; byte_size: number };

type Commun = {
  id: number;
  title: string;
  bucket_id: number;
  parent_id: number | null;
  position: number | null;
  created_at: string;
  updated_at: string;
};

export type ElementCoffre = Commun &
  (
    | { recordable_type: "Document" }
    | { recordable_type: "Upload"; file: Fichier | null; caption: string | null }
    | { recordable_type: "CloudLink"; cloud_link: { url: string | null; service: string | null } }
  );

export type Dossier = Commun & { recordable_type: "Vault" };

export type ContenuDossier = Dossier & { folders: Dossier[]; items: ElementCoffre[] };

// Ce que l'écran lit de MOI sur le dossier : « garder les dossiers ouverts »,
// les sous-dossiers que j'ai ouverts, et le zip du dossier.
export type ArchiveDossier = {
  state: "none" | "preparing" | "ready" | "missing";
  file: { filename: string; byte_size: number; download_url: string | null } | null;
};
export type VueDuLecteur = { keep_folders_open: boolean; open_folder_ids: number[]; archive: ArchiveDossier };

export type LectureDossier = { vault: ContenuDossier; truncated: boolean; view?: VueDuLecteur };

// Un maillon du fil d'Ariane, tel que le rend GET /recordings/:id.
export type Maillon = Commun & { recordable_type: string };

export type OutilProjet = { id: number; kind: string; name: string; enabled: boolean; root_recording_id: number | null };

export type FicheProjet = { id: number; name: string; status: string; writable: boolean; tools: OutilProjet[] };

export type Brouillon = {
  id: number;
  kind: string;
  title: string | null;
  body: string;
  publish_at: string | null;
  scheduled: boolean;
  destination_id: number | null;
};

export function useFicheProjet(id: number, hubId: number | null) {
  return useQuery<FicheProjet>({
    queryKey: ["projet", id, hubId],
    queryFn: ({ signal }) => api<{ project: FicheProjet }>(`/projects/${id}`, { signal, hubId }).then((r) => r.project),
    enabled: hubId !== null,
  });
}

export function useDossier(id: number | null, hubId: number | null, interroger = false) {
  return useQuery<LectureDossier>({
    queryKey: ["coffre-dossier", id, hubId],
    queryFn: ({ signal }) => api<LectureDossier>(`/vaults/${id}`, { signal, hubId }),
    enabled: id !== null && hubId !== null,
    // Le zip se prépare en arrière-plan : on relit tant qu'il n'est pas prêt.
    refetchInterval: (q) => (interroger && q.state.data?.view?.archive.state === "preparing" ? 4000 : false),
  });
}

// Ouvrir ou replier un sous-dossier en place, pour moi seul (PATCH
// /vaults/:id/expansion). Replier alors que « garder les dossiers ouverts » est
// actif fige les autres dossiers et éteint le réglage : on relit donc le parent.
export function useExpansionDossier(hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { id: number; ouvert: boolean }) =>
      api<void>(`/vaults/${v.id}/expansion`, { method: "PATCH", hubId, body: { open: v.ouvert } }),
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// « Garder les dossiers ouverts » : une préférence personnelle.
export function useGarderOuverts(hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (garder: boolean) =>
      api<{ keep_folders_open: boolean }>("/vault_folders/keep_open", { method: "PATCH", hubId, body: { keep_open: garder } }),
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// Les gestes groupés sur une sélection (v1 `vault_items#bulk`, ISC-154) :
// POST /vaults/:id/bulk { bulk_action, ids, target_folder_id, title, color }.
// « Télécharger » (le zip) a son propre geste : `useArchiveSelection`.
export type GesteGroupe = "move" | "copy" | "rename" | "color" | "archive" | "trash";
export type LotCoffre = { vaultId: number; hubId: number; action: GesteGroupe; ids: number[]; cible?: number | null; titre?: string; couleur?: string | null };

export function useGesteGroupe() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (l: LotCoffre) =>
      api<{ bulk_action: GesteGroupe; count: number }>(`/vaults/${l.vaultId}/bulk`, {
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
export function useArchiveSelection(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (l: { vaultId: number; ids: number[] }) =>
      api<{ bulk_action: "download"; count: number; archive: { state: "preparing" } }>(`/my/projects/${projetId}/vaults/${l.vaultId}/archive`, {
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
export type Rangement = { vaultId: number; hubId: number; ids: number[] };

export function useRangerCoffre() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (r: Rangement) => api<void>(`/vaults/${r.vaultId}/reorder`, { method: "PATCH", hubId: r.hubId, body: { ids: r.ids } }),
    onMutate: async (r) => {
      const cle = ["coffre-dossier", r.vaultId, r.hubId];
      await client.cancelQueries({ queryKey: cle });
      const avant = client.getQueryData<LectureDossier>(cle);
      if (avant) {
        const rang = (id: number) => r.ids.indexOf(id);
        const pose = <T extends { id: number; position: number | null }>(x: T): T => (rang(x.id) >= 0 ? { ...x, position: rang(x.id) } : x);
        client.setQueryData<LectureDossier>(cle, { ...avant, vault: { ...avant.vault, folders: avant.vault.folders.map(pose), items: avant.vault.items.map(pose) } });
      }
      return { avant, cle };
    },
    onError: (_e, _r, contexte) => {
      if (contexte?.avant) client.setQueryData(contexte.cle, contexte.avant);
    },
    onSettled: () => client.invalidateQueries({ queryKey: ["coffre-dossier"] }),
  });
}

// Les dossiers au-dessus de `depart`, de la racine jusqu'à son parent, à
// condition que la remontée atteigne la racine d'un coffre de CE projet en
// ne traversant que des dossiers de ce projet. Sinon null.
export async function remonter(
  depart: Maillon,
  racines: number[],
  projetId: number,
  lire: (id: number) => Promise<Maillon>,
): Promise<{ racine: number; ancetres: Maillon[] } | null> {
  const ancetres: Maillon[] = [];
  let maillon = depart;
  for (let i = 0; i < 50; i++) {
    if (maillon.recordable_type !== "Vault" || maillon.bucket_id !== projetId) return null;
    if (racines.includes(maillon.id)) return { racine: maillon.id, ancetres: ancetres.reverse() };
    if (maillon.parent_id === null) return null;
    maillon = await lire(maillon.parent_id);
    ancetres.push(maillon);
  }
  return null;
}

export function useFilDAriane(depart: Maillon | null, racines: number[], projetId: number, hubId: number | null) {
  return useQuery({
    queryKey: ["coffre-fil", depart?.id, depart?.parent_id, racines, projetId, hubId],
    queryFn: ({ signal }) =>
      remonter(depart as Maillon, racines, projetId, (id) =>
        api<{ recording: Maillon }>(`/recordings/${id}`, { signal, hubId }).then((r) => r.recording),
      ),
    enabled: depart !== null && hubId !== null && racines.length > 0,
  });
}

export function useBrouillons(hubId: number | null) {
  return useQuery<Brouillon[]>({
    queryKey: ["brouillons", hubId],
    queryFn: ({ signal }) => api<{ drafts: Brouillon[] }>("/drafts", { signal, hubId }).then((r) => r.drafts),
    enabled: hubId !== null,
  });
}
