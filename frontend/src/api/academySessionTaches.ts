import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";
import { projectTodosetKey, type TachesDuProjet } from "./projectTodoset";

// L'onglet « Tâches » d'une session Academy (GET /my/academy/sessions/:id/tasks,
// v1 `participant_lists/tasks`) : la matière de l'onglet Tâches du projet, plus
// « Ajouter une tâche » (POST .../tasks) et « Activer les tâches » (POST .../tasks/seed).
// La clé commence par ["academy", "taches"] : cocher ou ajouter dans une liste
// (api/projectTodoset.ts) la relit sans rien savoir de la session.

export type TachesSession = TachesDuProjet & {
  id: number;
  entete: EnteteSessionApi;
  can_write: boolean;
  can_enable: boolean;
  personnes: { id: number; nom: string }[];
  outil_url: string | null;
};

const cle = (id: string | number) => ["academy", "taches", "session", String(id)] as const;

export function useTachesSession(id: string | undefined) {
  return useQuery({
    queryKey: cle(id ?? ""),
    queryFn: () => api<{ academy_session_tasks: TachesSession }>(`/my/academy/sessions/${id}/tasks`).then((r) => r.academy_session_tasks),
    enabled: Boolean(id),
  });
}

function useGesteSession<V, R = unknown>(sessionId: number, projetId: number | null, appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    // Rendre la promesse garde le geste « en cours » jusqu'à la relecture : le
    // focus se pose ensuite sur l'onglet à jour.
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      if (projetId) void client.invalidateQueries({ queryKey: projectTodosetKey(projetId) });
      return client.invalidateQueries({ queryKey: cle(sessionId) });
    },
  });
}

export function useAjouterTacheSession(sessionId: number, projetId: number | null) {
  return useGesteSession(sessionId, projetId, (t: { title: string; due_on?: string; assignee_ids?: number[] }) =>
    api<{ tache: { id: number; title: string }; avertissement?: string }>(`/my/academy/sessions/${sessionId}/tasks`, { method: "POST", body: t }),
  );
}

export function useActiverTaches(sessionId: number, projetId: number | null) {
  return useGesteSession(sessionId, projetId, () => api(`/my/academy/sessions/${sessionId}/tasks/seed`, { method: "POST" }));
}
