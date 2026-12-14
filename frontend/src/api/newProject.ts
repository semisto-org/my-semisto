import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Nouveau projet » : GET /api/v1/my/projects/new (app/models/nouveau_projet.rb)
// dit ce que le formulaire propose dans le hub courant ; la création passe par
// POST /projects (projet vierge) ou POST /projects/from_template (modèle), avec
// le hub du formulaire en X-Hub-Id.

export type FormulaireNouveauProjet = {
  hub: { id: number; name: string };
  plusieurs_hubs: boolean;
  types: { value: string; label: string }[];
  type_par_defaut: string;
  types_avec_timesheets: string[];
  outils: { kind: string; label: string }[];
  outils_toujours: string[];
  modeles: { id: number; name: string }[];
};

export type ProjetCree = { project: { id: number; name: string } };

// `hubId` : le hub où le projet naîtra (`?hub=` de l'adresse, d'où viennent la liste et les redirections
// de la v1) ; sans lui, le hub courant.
export function useFormulaireNouveauProjet(hubId: number | null = null) {
  return useQuery<FormulaireNouveauProjet>({
    queryKey: ["new-project", hubId],
    queryFn: ({ signal }) => api<{ new_project: FormulaireNouveauProjet }>("/my/projects/new", { signal, hubId }).then((r) => r.new_project),
  });
}

export type ProjetVierge = { hubId: number; name: string; kind: string; time_tracking_enabled: boolean; tools: string[] };
export type ProjetDuModele = { hubId: number; template_id: number; name: string };

export function useCreerProjet() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ hubId, ...body }: ProjetVierge) => api<ProjetCree>("/projects", { method: "POST", body, hubId }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["my-projects"] }),
  });
}

export function useCreerDepuisModele() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ hubId, ...body }: ProjetDuModele) => api<ProjetCree>("/projects/from_template", { method: "POST", body, hubId }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["my-projects"] }),
  });
}
