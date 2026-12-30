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
  // La clé du type (`circle`, `design`…) : l'annuaire range les projets sans dossier par type.
  kind_key: string;
  // Mis en avant (un par pôle), hors QG : la rangée sous le bandeau du QG.
  featured: boolean;
  // Ouvert à tout le hub (sinon sur invitation) : le badge « Ouvert à tous » de l'annuaire.
  ouvert: boolean;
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

// Ce que l'accueil v1 montre au-dessus des listes, hub par hub (app/models/projets_personnels.rb).
export type AccueilDesProjets = {
  qg: Projet[];
  mis_en_avant: Projet[];
  actifs: { hub_id: number; total: number; personnes: { id: number; name: string }[] }[];
  modeles: { id: number; name: string; hub_id: number }[];
  // « Récemment visités » : les projets que j'ai ouverts (dix au plus, du plus récent), hors épinglés, QG et mis en avant.
  recents: { id: number; name: string; hub_id: number }[];
};

export type MesProjets = {
  vue: VueProjets;
  hubs: { id: number; name: string }[];
  // Les types dans l'ordre de l'annuaire, et les dossiers de mes hubs dans l'ordre posé à la main.
  types: { key: string; label: string }[];
  dossiers: { id: number; hub_id: number; name: string; icon: string | null }[];
  projets: Projet[];
  accueil: AccueilDesProjets;
};

const base = ["my-projects"] as const;

export function useMesProjets(vue: VueProjets, options?: { enabled?: boolean }) {
  return useQuery<MesProjets>({
    queryKey: [...base, vue],
    queryFn: ({ signal }) => api<{ my_projects: MesProjets }>(`/my/projects?view=${vue}`, { signal }).then((r) => r.my_projects),
    placeholderData: (precedent) => precedent,
    enabled: options?.enabled ?? true,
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
