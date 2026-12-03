import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { projectTodosetKey, type ListeTaches } from "./projectTodoset";
import type { FilDuRecording, Personne } from "./recordingThread";

// La page d'une liste de tâches : GET /api/v1/my/projects/:id/todolists/:id
// (app/models/liste_du_projet.rb). Les gestes passent par les portes
// existantes, avec le hub du projet en X-Hub-Id :
//   · créer : POST /todosets/:id/todolists { title, description }, qui rend
//     { recording: { id, … } } (RecordingResource) ;
//   · renommer, décrire : PATCH /todolists/:id { title, description } ;
//   · archiver, restaurer : POST /recordings/:id/archive|restore.

export type ProjectTodolist = FilDuRecording & {
  date: string;
  projet: { id: number; name: string; hub_id: number; archived: boolean; read_only: boolean; writable: boolean };
  todoset: { id: number; title: string };
  liste: ListeTaches & {
    status: "active" | "archived";
    auteur: Personne | null;
    created_at: string;
    description_html: string | null;
  };
  fraction: { done: number; total: number };
  edit: { description_editable: boolean; description_source_html: string | null } | null;
};

// Sous la clé de l'onglet Tâches : cocher ou ajouter depuis la page recharge
// aussi la page (TanStack invalide par préfixe), et inversement.
export const projectTodolistKey = (projetId: string | number, todolistId: string | number) =>
  [...projectTodosetKey(projetId), "liste", String(todolistId)] as const;

export function useProjectTodolist(projetId: string, todolistId: string) {
  return useQuery({
    queryKey: projectTodolistKey(projetId, todolistId),
    queryFn: ({ signal }) =>
      api<{ project_todolist: ProjectTodolist }>(`/my/projects/${encodeURIComponent(projetId)}/todolists/${encodeURIComponent(todolistId)}`, { signal }).then(
        (r) => r.project_todolist,
      ),
    enabled: Boolean(projetId && todolistId),
  });
}

// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que l'onglet (et la page de liste, sous sa clé) soit rechargé.
function useGesteDeListe<V, R>(projetId: string, appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: homeQueryKey });
      return Promise.all([client.invalidateQueries({ queryKey: projectTodosetKey(projetId) }), client.invalidateQueries({ queryKey: ["academy", "taches"] })]);
    },
  });
}

export function useCreateTodolist(projetId: string) {
  return useGesteDeListe(projetId, (l: { todosetId: number; hubId: number; title: string; description: string }) =>
    api<{ recording: { id: number } }>(`/todosets/${l.todosetId}/todolists`, {
      method: "POST",
      body: { title: l.title, description: l.description },
      hubId: l.hubId,
    }),
  );
}

// `description` absente : la description ne change pas (une description qui
// porte une pièce jointe ne se reprend pas dans l'éditeur).
export function useUpdateTodolist(projetId: string, todolistId: number) {
  return useGesteDeListe(projetId, (l: { hubId: number; title: string; description?: string }) =>
    api(`/todolists/${todolistId}`, {
      method: "PATCH",
      body: l.description === undefined ? { title: l.title } : { title: l.title, description: l.description },
      hubId: l.hubId,
    }),
  );
}

export function useArchiveTodolist(projetId: string, todolistId: number) {
  return useGesteDeListe(projetId, (a: { hubId: number; archiver: boolean }) =>
    api(`/recordings/${todolistId}/${a.archiver ? "archive" : "restore"}`, { method: "POST", hubId: a.hubId }),
  );
}
