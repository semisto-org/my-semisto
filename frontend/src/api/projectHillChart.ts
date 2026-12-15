import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { projectTodosetKey } from "./projectTodoset";

// Modèles de listes de tâches d'un projet (anciennement colocalisés avec le
// client Hill Chart, retiré de l'UI Tâches).

export type ModeleDeListe = { id: number; name: string; tasks: number; items: { title: string; offset: string | null }[] };
export type ModelesDeListe = {
  projet: { id: number; name: string; hub_id: number };
  todoset: { id: number; title: string };
  todolist_templates: ModeleDeListe[];
  can_manage: boolean;
  read_only: boolean;
};

export const modelesKey = (id: string | number) => ["project-todolist-templates", String(id)] as const;

export function useModelesDeListe(id: string) {
  return useQuery({
    queryKey: modelesKey(id),
    queryFn: ({ signal }) => api<ModelesDeListe>(`/my/projects/${encodeURIComponent(id)}/todolist_templates`, { signal }),
    enabled: id !== "",
  });
}

export function useUtiliserModele(id: string) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: { hubId: number; templateId: number; anchor: string }) =>
      api<{ liste: { id: number; title: string; tasks: number } }>(`/my/projects/${encodeURIComponent(id)}/template_copies`, {
        method: "POST",
        hubId: m.hubId,
        body: { template_id: m.templateId, anchor: m.anchor },
      }),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: projectTodosetKey(id) });
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
    },
  });
}
