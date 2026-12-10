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

export type LectureDossier = { vault: ContenuDossier; truncated: boolean };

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

export function useDossier(id: number | null, hubId: number | null) {
  return useQuery<LectureDossier>({
    queryKey: ["coffre-dossier", id, hubId],
    queryFn: ({ signal }) => api<LectureDossier>(`/vaults/${id}`, { signal, hubId }),
    enabled: id !== null && hubId !== null,
  });
}

// Les gestes groupés sur une sélection (v1 `vault_items#bulk`, ISC-154) :
// POST /vaults/:id/bulk { bulk_action, ids, target_folder_id, title, color }.
// « Télécharger » (le zip) est écarté de l'API : il fabrique un fichier.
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
