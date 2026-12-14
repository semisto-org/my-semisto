import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Projet } from "./myProjects";

// Les dossiers de projets, d'après `folders#show` et la rangée « Dossiers » de la
// v1 (app/models/dossiers_des_projets.rb).
//   · GET /my/folders       la rangée de chacun de mes hubs (jamais un dossier dont
//                           on ne voit aucun projet) ;
//   · GET /my/folders/:id   la page d'un dossier, dans le hub choisi (X-Hub-Id) ;
//   · POST|PATCH|DELETE /folders[/:id]   créer, renommer, supprimer (les projets
//     d'un dossier supprimé en sortent, ils ne sont pas supprimés) ;
//   · PATCH /projects/:id/filing { folder_id }  ranger un projet (ou l'en sortir :
//     folder_id vide), la porte de la v1 (glisser-déposer de l'accueil), ouverte à
//     tout membre qui voit le projet ; `PATCH /projects/:id { folder_id }` reste
//     réservé aux admins ;
//   · PATCH /folders/reorder { order: [{ id, position }] }  l'ordre de la rangée.

export type DossierLigne = { id: number; hub_id: number; name: string; icon: string | null; color: string; projets_total: number };

export type ActiviteDuDossier = {
  id: number;
  acteur: string | null;
  texte: string;
  contexte: string | null;
  le: string;
  lien: { app: string } | { v1: string } | null;
};

export type PageDuDossier = {
  dossier: DossierLigne;
  hub: { id: number; name: string };
  projets: Projet[];
  activite: ActiviteDuDossier[];
  archives_total: number;
};

const base = ["project-folders"] as const;

export function useMesDossiers() {
  return useQuery<DossierLigne[]>({
    queryKey: [...base, "rangee"],
    queryFn: ({ signal }) => api<{ my_folders: { dossiers: DossierLigne[] } }>("/my/folders", { signal }).then((r) => r.my_folders.dossiers),
    retry: false,
  });
}

export function useDossier(id: number, hubId: number | null) {
  return useQuery<PageDuDossier>({
    queryKey: [...base, "page", id, hubId],
    queryFn: ({ signal }) => api<{ my_folder: PageDuDossier }>(`/my/folders/${id}`, { signal, hubId }).then((r) => r.my_folder),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

// Tout ce qui touche un dossier relit la rangée, les pages de dossier et la liste des projets.
function useRelire() {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: base }),
      client.invalidateQueries({ queryKey: ["my-projects"] }),
      client.invalidateQueries({ queryKey: ["project-archives"] }),
    ]);
}

export type ChampsDossier = { name: string; color?: string; icon?: string };

export function useCreerDossier() {
  const relire = useRelire();
  return useMutation({
    mutationFn: ({ hubId, ...champs }: ChampsDossier & { hubId: number }) =>
      api<{ folder: { id: number; name: string } }>("/folders", { method: "POST", body: champs, hubId }).then((r) => r.folder),
    onSuccess: relire,
  });
}

export function useModifierDossier(id: number, hubId: number) {
  const relire = useRelire();
  return useMutation({
    mutationFn: (champs: ChampsDossier) => api(`/folders/${id}`, { method: "PATCH", body: champs, hubId }),
    onSuccess: relire,
  });
}

export function useSupprimerDossier(id: number, hubId: number) {
  const client = useQueryClient();
  const relire = useRelire();
  return useMutation({
    mutationFn: () => api(`/folders/${id}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      // La page du dossier supprimé n'existe plus : la relire répondrait 404.
      client.removeQueries({ queryKey: [...base, "page", id] });
      return relire();
    },
  });
}

// Ranger un projet dans un dossier du même hub, ou l'en sortir (`dossierId` null).
export function useRanger() {
  const relire = useRelire();
  return useMutation({
    mutationFn: (r: { projetId: number; hubId: number; dossierId: number | null }) =>
      api(`/projects/${r.projetId}/filing`, { method: "PATCH", body: { folder_id: r.dossierId ?? "" }, hubId: r.hubId }),
    onSuccess: relire,
  });
}

// Poser l'ordre de la rangée d'un hub : les dossiers dans l'ordre voulu.
export function useOrdonnerDossiers() {
  const relire = useRelire();
  return useMutation({
    mutationFn: (o: { hubId: number; ids: number[] }) =>
      api("/folders/reorder", { method: "PATCH", body: { order: o.ids.map((id, position) => ({ id, position })) }, hubId: o.hubId }),
    onSuccess: relire,
  });
}
