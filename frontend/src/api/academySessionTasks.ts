import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";
import { projectTodosetKey, type ProjectTasks } from "./projectTodoset";

// L'onglet « Tâches » d'une session Academy (GET /my/academy/sessions/:id/tasks,
// v1 `participant_lists/tasks`) : la matière de l'onglet Tâches du projet, plus
// « Ajouter une tâche » (POST .../tasks) et « Activer les tâches » (POST .../tasks/seed).
// La clé commence par ["academy", "taches"] : cocher ou ajouter dans une liste
// (api/projectTodoset.ts) la relit sans rien savoir de la session.

export type SessionTasks = ProjectTasks & {
  id: number;
  header: ApiSessionHeader;
  can_write: boolean;
  can_enable: boolean;
  people: { id: number; name: string }[];
  tool_url: string | null;
};

const key = (id: string | number) => ["academy", "taches", "session", String(id)] as const;

export function useSessionTasks(id: string | undefined) {
  return useQuery({
    queryKey: key(id ?? ""),
    queryFn: () => api<{ academy_session_tasks: SessionTasks }>(`/my/academy/sessions/${id}/tasks`).then((r) => r.academy_session_tasks),
    enabled: Boolean(id),
  });
}

// Les activités Academy dans la section « Tâches » (GET /my/hub_tasks/academy_activities) : une carte par
// activité, pour la liste unique qu'elle montre aussi sur sa page. Même début de clé : cocher relit les cartes.
export type ActivityCard = {
  id: number;
  project_id: number;
  name: string;
  from: string | null;
  until: string | null;
  open: number;
  done: number;
  overdue: number;
  dated: boolean;
  mine: boolean;
  preview: { id: number; title: string; due_on: string | null }[];
  people: { id: number; name: string }[];
};

const cardsKey = ["academy", "taches", "cards"] as const;

export function useActivityCards() {
  return useQuery({
    queryKey: cardsKey,
    queryFn: () => api<{ academy_activities: ActivityCard[] }>("/my/hub_tasks/academy_activities").then((r) => r.academy_activities),
  });
}

function useSessionAction<V, R = unknown>(sessionId: number, projectId: number | null, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    // Rendre la promesse garde le geste « en cours » jusqu'à la relecture : le
    // focus se pose ensuite sur l'onglet à jour.
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      if (projectId) void client.invalidateQueries({ queryKey: projectTodosetKey(projectId) });
      void client.invalidateQueries({ queryKey: cardsKey });
      return client.invalidateQueries({ queryKey: key(sessionId) });
    },
  });
}

export function useAddSessionTask(sessionId: number, projectId: number | null) {
  return useSessionAction(sessionId, projectId, (t: { title: string; due_on?: string; assignee_ids?: number[] }) =>
    api<{ task: { id: number; title: string }; warning?: string }>(`/my/academy/sessions/${sessionId}/tasks`, { method: "POST", body: t }),
  );
}

export function useEnableTasks(sessionId: number, projectId: number | null) {
  return useSessionAction(sessionId, projectId, () => api(`/my/academy/sessions/${sessionId}/tasks/seed`, { method: "POST" }));
}
