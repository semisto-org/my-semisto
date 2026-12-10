import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects, tous hubs fusionnés (app/models/projets_personnels.rb).
// L'épingle passe par le geste du projet (PATCH/DELETE /projects/:id/star),
// avec le hub du projet en X-Hub-Id.

export type PoleProjet = { key: string; label: string; color: string };

export type Projet = {
  id: number;
  name: string;
  hub_id: number;
  // Le dossier où le projet est rangé (null : « Sans dossier »).
  folder_id: number | null;
  kind: string;
  pole: PoleProjet | null;
  resume: string | null;
  archived: boolean;
  hq: boolean;
  member: boolean;
  starred: boolean;
  read_only: boolean;
  membres: { id: number; name: string }[];
  membres_total: number;
  derniere_activite: string;
  nouveau: boolean;
};

export type VueProjets = "miens" | "tous";

export type MesProjets = { vue: VueProjets; hubs: { id: number; name: string }[]; projets: Projet[] };

const base = ["my-projects"] as const;

export function useMesProjets(vue: VueProjets) {
  return useQuery<MesProjets>({
    queryKey: [...base, vue],
    queryFn: ({ signal }) => api<{ my_projects: MesProjets }>(`/my/projects?vue=${vue}`, { signal }).then((r) => r.my_projects),
    placeholderData: (precedent) => precedent,
  });
}

export function useEpingler() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (p: { id: number; hubId: number; epingle: boolean }) =>
      api(`/projects/${p.id}/star`, { method: p.epingle ? "PATCH" : "DELETE", hubId: p.hubId }),
    // Rendre la promesse garde la mutation « en cours » jusqu'à la liste rechargée.
    // L'épingle se lit aussi sur la page d'un dossier.
    onSettled: () => Promise.all([client.invalidateQueries({ queryKey: base }), client.invalidateQueries({ queryKey: ["project-folders"] })]),
  });
}
