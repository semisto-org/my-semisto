import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { bucketApi } from "../pages/project/taskBucket";
import { homeQueryKey } from "./home";
import { projectTodosetKey, type TaskList } from "./projectTodoset";
import type { RecordingThread, Person } from "./recordingThread";

// La page d'une liste de tâches : GET /api/v1/my/projects/:id/todolists/:id
// (app/models/liste_du_projet.rb). Les gestes passent par les portes
// existantes, avec le hub du projet en X-Hub-Id :
//   · créer : POST /todosets/:id/todolists { title, description }, qui rend
//     { recording: { id, … } } (RecordingResource) ;
//   · renommer, décrire : PATCH /todolists/:id { title, description } ;
//   · archiver, restaurer : POST /recordings/:id/archive|restore ;
//   · mettre à la corbeille : DELETE /recordings/:id (la restauration se fait
//     depuis la corbeille du projet, POST /recordings/:id/restore).

export type ListFile = { id: number; name: string; size: number; type: string; added_at: string; url: string };

export type ProjectTodolist = RecordingThread & {
  date: string;
  project: { id: number; name: string; hub_id: number; archived: boolean; read_only: boolean; writable: boolean };
  // Pour qui écrit : à qui assigner une tâche, et les autres listes dont celle-ci peut devenir un groupe.
  todoset: { id: number; title: string; people?: { id: number; name: string }[]; other_lists?: { id: number; title: string }[] };
  list: TaskList & {
    status: "active" | "archived";
    author: Person | null;
    created_at: string;
    description_html: string | null;
  };
  // The hub's « Tâches » section only.
  files?: ListFile[] | null;
  fraction: { done: number; total: number };
  edit: { description_editable: boolean; description_source_html: string | null } | null;
};

// Sous la clé de l'onglet Tâches : cocher ou ajouter depuis la page recharge
// aussi la page (TanStack invalide par préfixe), et inversement.
export const projectTodolistKey = (projectId: string | number, todolistId: string | number) =>
  [...projectTodosetKey(projectId), "liste", String(todolistId)] as const;

export function useProjectTodolist(projectId: string, todolistId: string) {
  return useQuery({
    queryKey: projectTodolistKey(projectId, todolistId),
    queryFn: ({ signal }) =>
      api<{ project_todolist: ProjectTodolist }>(`${bucketApi(projectId)}/todolists/${encodeURIComponent(todolistId)}`, { signal }).then(
        (r) => r.project_todolist,
      ),
    enabled: Boolean(projectId && todolistId),
  });
}

// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que l'onglet (et la page de liste, sous sa clé) soit rechargé.
function useListAction<V, R>(projectId: string, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: homeQueryKey });
      return Promise.all([client.invalidateQueries({ queryKey: projectTodosetKey(projectId) }), client.invalidateQueries({ queryKey: ["academy", "taches"] })]);
    },
  });
}

export function useCreateTodolist(projectId: string) {
  return useListAction(projectId, (l: { todosetId: number; hubId: number; title: string; description: string }) =>
    api<{ recording: { id: number } }>(`/todosets/${l.todosetId}/todolists`, {
      method: "POST",
      body: { title: l.title, description: l.description },
      hubId: l.hubId,
    }),
  );
}

// `description` absente : la description ne change pas (une description qui
// porte une pièce jointe ne se reprend pas dans l'éditeur).
export function useUpdateTodolist(projectId: string, todolistId: number) {
  return useListAction(projectId, (l: { hubId: number; title: string; description?: string }) =>
    api(`/todolists/${todolistId}`, {
      method: "PATCH",
      body: l.description === undefined ? { title: l.title } : { title: l.title, description: l.description },
      hubId: l.hubId,
    }),
  );
}

export function useArchiveTodolist(projectId: string, todolistId: number) {
  return useListAction(projectId, (a: { hubId: number; archiver: boolean }) =>
    api(`/recordings/${todolistId}/${a.archiver ? "archive" : "restore"}`, { method: "POST", hubId: a.hubId }),
  );
}

// La corbeille : la page n'existe plus ensuite (la recharger répondrait 404),
// seuls l'onglet Tâches et l'accueil se rechargent.
export function usePutListToTrash(projectId: string, todolistId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hubId: number) => api(`/recordings/${todolistId}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      client.removeQueries({ queryKey: projectTodolistKey(projectId, todolistId) });
      void client.invalidateQueries({ queryKey: homeQueryKey });
      void client.invalidateQueries({ queryKey: ["project-trash"] });
      return Promise.all([client.invalidateQueries({ queryKey: projectTodosetKey(projectId) }), client.invalidateQueries({ queryKey: ["academy", "taches"] })]);
    },
  });
}
