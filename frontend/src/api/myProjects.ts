import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects, tous hubs fusionnés (app/models/personal_projects.rb).
// L'épingle passe par le geste du projet (PATCH/DELETE /projects/:id/star),
// avec le hub du projet en X-Hub-Id.

export type PoleProject = { key: string; label: string; color: string };

export type Project = {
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
  opened: boolean;
  pole: PoleProject | null;
  digest: string | null;
  archived: boolean;
  hq: boolean;
  member: boolean;
  starred: boolean;
  read_only: boolean;
  members: { id: number; name: string }[];
  members_total: number;
  last_activity: string;
  new_item: boolean;
};

export type ProjectView = "mine" | "all";

// Ce que l'accueil v1 montre au-dessus des listes, hub par hub (app/models/personal_projects.rb).
export type ProjectHome = {
  qg: Project[];
  featured: Project[];
  active: { hub_id: number; total: number; people: { id: number; name: string }[] }[];
  templates: { id: number; name: string; hub_id: number }[];
  // « Récemment visités » : les projets que j'ai ouverts (dix au plus, du plus récent), hors épinglés, QG et mis en avant.
  recent: { id: number; name: string; hub_id: number }[];
};

export type MyProjects = {
  view: ProjectView;
  hubs: { id: number; name: string }[];
  // Les types dans l'ordre de l'annuaire, et les dossiers de mes hubs dans l'ordre posé à la main.
  types: { key: string; label: string }[];
  folders: { id: number; hub_id: number; name: string; icon: string | null }[];
  projects: Project[];
  home: ProjectHome;
};

const base = ["my-projects"] as const;

export function useMyProjects(view: ProjectView, options?: { enabled?: boolean }) {
  return useQuery<MyProjects>({
    queryKey: [...base, view],
    queryFn: ({ signal }) => api<{ my_projects: MyProjects }>(`/my/projects?view=${view}`, { signal }).then((r) => r.my_projects),
    placeholderData: (previous) => previous,
    enabled: options?.enabled ?? true,
  });
}

export function usePin() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (p: { id: number; hubId: number; pinned: boolean }) =>
      api(`/projects/${p.id}/star`, { method: p.pinned ? "PATCH" : "DELETE", hubId: p.hubId }),
    // Rendre la promesse garde la mutation « en cours » jusqu'à la liste rechargée.
    // L'épingle se lit aussi sur la page d'un dossier.
    onSettled: () => Promise.all([client.invalidateQueries({ queryKey: base }), client.invalidateQueries({ queryKey: ["project-folders"] })]),
  });
}
