import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { Tab } from "./academy";
import { api } from "./client";
import type { ProjectTasks } from "./projectTodoset";

// Trois onglets de la lentille Academy, réservés au grant `academio` (403
// `insufficient_scope` sans lui). Les types suivent les entrées OpenAPI des
// mêmes routes.

// ── Tâches : GET/POST /my/academy/tasks ─────────────────────────────────────

export type TaskBlock = ProjectTasks & {
  id: number;
  name: string;
  color: string | null;
  from: string | null;
  until: string | null;
  open_action: { label: string; url: string } | null;
};

export type AcademyTasks = {
  tabs: Tab[];
  filter: { mine: boolean; session_id: number | null };
  sessions: { id: number; name: string; from: string | null; until: string | null; group: "a_venir" | "passees" }[];
  destinations: { id: number; name: string }[];
  people: { id: number; name: string }[];
  projects: TaskBlock[];
};

export const academyTasksKey = ["academy", "taches"] as const;

export function useAcademyTasks(mine: boolean, sessionId: number | null, enabled = true) {
  const params = new URLSearchParams();
  if (sessionId) params.set("session_id", String(sessionId));
  if (mine) params.set("filter", "mine");
  const continuation = params.toString();
  return useQuery({
    queryKey: [...academyTasksKey, mine, sessionId],
    queryFn: ({ signal }) => api<{ academy_tasks: AcademyTasks }>(`/my/academy/tasks${continuation ? `?${continuation}` : ""}`, { signal }).then((r) => r.academy_tasks),
    // Changer de filtre garde la page affichée le temps de lire la suivante.
    placeholderData: (previous) => previous,
    enabled,
  });
}

export type NewAcademyTask = { project_id: number; title: string; due_on?: string; assignee_ids?: number[] };

export function useAddAcademyTask() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: NewAcademyTask) =>
      api<{ task: { id: number; title: string; project_id: number } }>("/my/academy/tasks", { method: "POST", body: body }).then((r) => r.task),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      return client.invalidateQueries({ queryKey: academyTasksKey });
    },
  });
}

// « Nouvelle liste » d'un projet sans outil Tâches (POST /my/academy/tasks/lists) :
// l'outil et la liste naissent en un geste, comme `academio/tasks#create_list` en v1.
export type NewAcademyList = { project_id: number; title: string; description?: string; track_on_hill?: boolean };

export function useNewAcademyList() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: NewAcademyList) =>
      api<{ list: { id: number; title: string; project_id: number; todoset_id: number } }>("/my/academy/tasks/lists", { method: "POST", body: body }).then(
        (r) => r.list,
      ),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      return client.invalidateQueries({ queryKey: academyTasksKey });
    },
  });
}

// ── Documents : GET /my/academy/documents ───────────────────────────────────

export type DocumentsAcademy = {
  tabs: Tab[];
  project: { id: number; name: string } | null;
  root_id: number | null;
  trainers_folder_id: number | null;
  can_write: boolean;
  trainers_review: string;
  absence: { key: "no_project" | "no_vault" | "no_access"; title: string; text: string } | null;
};

export function useDocumentsAcademy(enabled = true) {
  return useQuery({
    queryKey: ["academy", "documents"],
    queryFn: ({ signal }) => api<{ academy_documents: DocumentsAcademy }>("/my/academy/documents", { signal }).then((r) => r.academy_documents),
    enabled,
  });
}

// « Espace formateur » : le dossier partagé avec les formateur·rices naît à l'ouverture de l'onglet par quelqu'un qui peut
// écrire dans le projet (la v1 le créait en rendant la page). Idempotent côté serveur.
export function useTrainerFolder() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ trainers_folder_id: number }>("/my/academy/documents/trainers_folder", { method: "POST" }),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["coffre-dossier"] });
      return client.invalidateQueries({ queryKey: ["academy", "documents"] });
    },
  });
}
