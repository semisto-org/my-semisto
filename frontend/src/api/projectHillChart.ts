import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { projectTodosetKey } from "./projectTodoset";

// Modèles de listes de tâches d'un projet (anciennement colocalisés avec le
// client Hill Chart, retiré de l'UI Tâches).

export type ListTemplate = { id: number; name: string; tasks: number; items: { title: string; offset: string | null }[] };
export type ListTemplatesView = {
  project: { id: number; name: string; hub_id: number };
  todoset: { id: number; title: string };
  todolist_templates: ListTemplate[];
  can_manage: boolean;
  read_only: boolean;
};

export const templatesKey = (id: string | number) => ["project-todolist-templates", String(id)] as const;

export function useListTemplates(id: string) {
  return useQuery({
    queryKey: templatesKey(id),
    queryFn: ({ signal }) => api<ListTemplatesView>(`/my/projects/${encodeURIComponent(id)}/todolist_templates`, { signal }),
    enabled: id !== "",
  });
}

export function useTemplate(id: string) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: { hubId: number; templateId: number; anchor: string }) =>
      api<{ list: { id: number; title: string; tasks: number } }>(`/my/projects/${encodeURIComponent(id)}/template_copies`, {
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
