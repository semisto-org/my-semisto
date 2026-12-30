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
  nom: string;
  couleur: string | null;
  du: string | null;
  au: string | null;
  ouvrir: { libelle: string; url: string } | null;
};

export type AcademyTasks = {
  onglets: Tab[];
  filtre: { miennes: boolean; session_id: number | null };
  sessions: { id: number; nom: string; du: string | null; au: string | null; groupe: "a_venir" | "passees" }[];
  destinations: { id: number; nom: string }[];
  personnes: { id: number; nom: string }[];
  projets: TaskBlock[];
};

export const academyTasksKey = ["academy", "taches"] as const;

export function useAcademyTasks(mine: boolean, sessionId: number | null, enabled = true) {
  const params = new URLSearchParams();
  if (sessionId) params.set("session_id", String(sessionId));
  if (mine) params.set("filter", "miennes");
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
      api<{ tache: { id: number; title: string; project_id: number } }>("/my/academy/tasks", { method: "POST", body: body }).then((r) => r.tache),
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
      api<{ liste: { id: number; title: string; project_id: number; todoset_id: number } }>("/my/academy/tasks/lists", { method: "POST", body: body }).then(
        (r) => r.liste,
      ),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      return client.invalidateQueries({ queryKey: academyTasksKey });
    },
  });
}

// ── Documents : GET /my/academy/documents ───────────────────────────────────

export type DocumentsAcademy = {
  onglets: Tab[];
  projet: { id: number; nom: string } | null;
  racine_id: number | null;
  dossier_formateurs_id: number | null;
  peut_ecrire: boolean;
  avis_formateurs: string;
  absence: { cle: "no_project" | "no_vault" | "no_access"; titre: string; texte: string } | null;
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
    mutationFn: () => api<{ dossier_formateurs_id: number }>("/my/academy/documents/trainers_folder", { method: "POST" }),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["coffre-dossier"] });
      return client.invalidateQueries({ queryKey: ["academy", "documents"] });
    },
  });
}
