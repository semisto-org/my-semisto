import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { LISTES_DOCUMENTS } from "./projectDocument";

// Les dossiers d'un coffre « Docs & fichiers », résolus dans le hub du projet :
//   · POST  /my/projects/:id/folders : créer dans un dossier ;
//   · PATCH /my/projects/:id/folders/:folderId : renommer ;
//   · GET   /my/projects/:id/folders/:folderId/destinations : où le déplacer ;
//   · PATCH /my/projects/:id/folders/:folderId/move : déplacer.
// La racine d'un coffre (l'outil lui-même) ne se renomme ni ne se déplace.

export type Dossier = { id: number; title: string; parent_id: number | null };
export type Destinations = { folder: Dossier; destinations: { id: number; title: string; plus_haut: boolean }[] };

export const lienNouveauDossier = (projetId: number, dossierId: number) => `/projets/${projetId}/documents/dossiers/nouveau?dossier=${dossierId}`;
export const lienModifierDossier = (projetId: number, dossierId: number) => `/projets/${projetId}/documents/dossier/${dossierId}/modifier`;
const destinationsKey = (projetId: number, dossierId: number) => ["project-folder-destinations", projetId, dossierId] as const;

export function useDestinationsDuDossier(projetId: number, dossierId: number) {
  return useQuery<Destinations>({
    queryKey: destinationsKey(projetId, dossierId),
    queryFn: ({ signal }) => api<Destinations>(`/my/projects/${projetId}/folders/${dossierId}/destinations`, { signal }),
    enabled: Number.isInteger(projetId) && projetId > 0 && Number.isInteger(dossierId) && dossierId > 0,
    refetchOnWindowFocus: false,
  });
}

function useGesteDossier<V>(projetId: number, appel: (v: V) => Promise<{ folder: Dossier }>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () =>
      Promise.all([["project-folder-destinations", projetId], ...LISTES_DOCUMENTS].map((queryKey) => client.invalidateQueries({ queryKey }))),
  });
}

export function useCreerDossier(projetId: number) {
  return useGesteDossier(projetId, (d: { vaultId: number; title: string }) =>
    api<{ folder: Dossier }>(`/my/projects/${projetId}/folders`, { method: "POST", body: { vault_id: d.vaultId, title: d.title } }),
  );
}

export function useRenommerDossier(projetId: number, dossierId: number) {
  return useGesteDossier(projetId, (title: string) =>
    api<{ folder: Dossier }>(`/my/projects/${projetId}/folders/${dossierId}`, { method: "PATCH", body: { title } }),
  );
}

export function useDeplacerDossier(projetId: number, dossierId: number) {
  return useGesteDossier(projetId, (targetId: number) =>
    api<{ folder: Dossier }>(`/my/projects/${projetId}/folders/${dossierId}/move`, { method: "PATCH", body: { target_id: targetId } }),
  );
}
