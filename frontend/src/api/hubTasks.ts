import { useMutation, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { projectTodosetKey } from "./projectTodoset";
import { COLLECTIF } from "../pages/projet/seauDesTaches";

// La section « Tâches » du collectif (hors projet) : ses lectures passent par les
// mêmes hooks que l'onglet d'un projet, avec le seau `COLLECTIF`
// (api/projectTodoset.ts, projectTodolist.ts, projectTodo.ts). Ici, le seul geste
// qui lui est propre : y migrer une liste (ou une tâche) d'un projet.
// POST /api/v1/my/hub_tasks/import { recording_id, destination_id? }.

export type ElementMigre = { id: number; type: "todolist" | "todo"; title: string; parent_id: number };

export function useMigrerVersLesTaches(projetId: string | number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (a: { recordingId: number; destinationId?: number; hubId: number }) =>
      api<{ item: ElementMigre }>("/my/hub_tasks/import", {
        method: "POST",
        body: { recording_id: a.recordingId, ...(a.destinationId ? { destination_id: a.destinationId } : {}) },
        hubId: a.hubId,
      }).then((r) => r.item),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: projectTodosetKey(projetId) });
      void client.invalidateQueries({ queryKey: projectTodosetKey(COLLECTIF) });
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      void client.invalidateQueries({ queryKey: homeQueryKey });
    },
  });
}
