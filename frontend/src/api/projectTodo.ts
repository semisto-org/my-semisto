import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { VoiceNote } from "./messaging";
import type { RecordingReference } from "./recordingThread";
import type { CommentMenuData } from "../components/CommentCard";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { projectTodosetKey } from "./projectTodoset";
import { bucketApi, isCollective, type Bucket } from "../pages/project/taskBucket";

// GET /api/v1/my/projects/:id/todos/:todoId: the page of one to-do, resolved in
// the project's hub (app/models/project_todo_page.rb). The `*_html` fields are
// rendered and sanitized by ActionText on the server: the only HTML the screen
// injects. Gestures go through the existing doors (PATCH /todos/:id, the
// spine's /recordings/:id/...), with the project's hub in X-Hub-Id.

export type Person = { id: number | null; name: string };

export type TodoSubtask = { id: number; title: string; completed: boolean; due_on: string | null; assignees: Person[] };

export type TodoComment = CommentMenuData & { author: Person | null; created_at: string; voice_note: VoiceNote | null };

export type TodoRecurrence = {
  role: "series" | "instance";
  label: string | null;
  series: { id: number; title: string } | null;
  instances: { id: number; title: string; completed: boolean; due_on: string | null }[];
};

// The « Répéter » field (v1 todos/show): only for someone who can write, on a to-do with a due date
// that is not an occurrence. `options` is the v1 palette, in its order.
export type TodoRepeat = { rule: string; until: string | null; options: { value: string; label: string }[] };

export type ProjectTodo = {
  // `collectif` : la tâche vit dans la section « Tâches » du hub, hors projet (`id` est alors celui du seau).
  project: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean; collective?: boolean };
  todoset: { id: number; title: string };
  list: { id: number; title: string } | null;
  group: { id: number; title: string } | null;
  parent_todo: { id: number; title: string } | null;
  todo: {
    id: number;
    title: string;
    status: string;
    completed: boolean;
    completed_at: string | null;
    completer: Person | null;
    creator: Person | null;
    created_at: string;
    due_on: string | null;
    notes_html: string | null;
    notes_editable: boolean;
    // The notes as the editor takes them back (attachments described); null when read-only.
    notes_source_html: string | null;
    assignees: Person[];
    completion_watchers: Person[];
    recurrence: TodoRecurrence | null;
    repeat: TodoRepeat | null;
    // « Tâche prioritaire » (v1 menu de la ligne) : offerte à qui écrit, sur une tâche ni cochée ni série.
    up_next: { on: boolean } | null;
    // « Ranger sous une tâche » : les voisines qui peuvent l'accueillir (vide : le geste n'est pas offert).
    nest_hosts: { id: number; title: string }[];
  };
  subtasks: TodoSubtask[];
  comments: TodoComment[];
  boosts: { id: number; content: string; author: Person | null; mine?: boolean }[];
  subscribers: Person[];
  subscribed: boolean;
  // « Référencé dans » : les endroits qui lient cette tâche, que je peux voir.
  references?: RecordingReference[];
  people: { id: number; name: string }[];
};

export type Destination = { project: { id: number; name: string; collective?: boolean }; entries: { id: number; label: string }[] };
export type Destinations = { move: Destination[]; copy: Destination[] };

export const projectTodoKey = (projectId: Bucket, todoId: number) => ["project-todo", String(projectId), todoId] as const;

const valid = (n: number) => Number.isInteger(n) && n > 0;
// Un projet (id numérique) ou la section « Tâches » du collectif.
const validBucket = (s: Bucket) => isCollective(s) || valid(Number(s));

export function useProjectTodo(projectId: Bucket, todoId: number) {
  return useQuery<ProjectTodo>({
    queryKey: projectTodoKey(projectId, todoId),
    queryFn: ({ signal }) => api<{ project_todo: ProjectTodo }>(`${bucketApi(projectId)}/todos/${todoId}`, { signal }).then((r) => r.project_todo),
    enabled: validBucket(projectId) && valid(todoId),
  });
}

// Read only when the move or copy gesture opens, like v1.
export function useTodoDestinations(projectId: Bucket, todoId: number, enabled: boolean) {
  return useQuery<Destinations>({
    queryKey: ["project-todo-destinations", String(projectId), todoId],
    queryFn: ({ signal }) =>
      api<{ destinations: Destinations }>(`${bucketApi(projectId)}/todos/${todoId}/destinations`, { signal }).then((r) => r.destinations),
    enabled: enabled && validBucket(projectId) && valid(todoId),
    staleTime: 0,
  });
}

// A gesture reloads the page AND what shows the to-do elsewhere (the Tasks tab,
// « Mes tâches », the home page). Returning the invalidation keeps the mutation
// pending until the page is up to date, so focus lands on fresh content.
function useGesture<V, R = unknown>(projectId: Bucket, todoId: number, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: projectTodosetKey(projectId) });
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      void client.invalidateQueries({ queryKey: homeQueryKey });
      return client.invalidateQueries({ queryKey: projectTodoKey(projectId, todoId) });
    },
  });
}

export type TodoFields = {
  title?: string;
  notes?: string;
  due_on?: string;
  recurrence?: string;
  recurrence_until?: string;
  assignee_ids?: number[];
  completion_watcher_ids?: number[];
  completed?: boolean;
};

// PATCH /todos/:id answers `absent_assignees` when someone assigned is away:
// the assignment holds, the screen says it (v1 flash, #823).
export type TodoUpdateResult = { absent_assignees?: { id: number; name: string; back_on: string | null }[] };

export function useUpdateTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (u: { hubId: number; id?: number; fields: TodoFields }) =>
    api<TodoUpdateResult>(`/todos/${u.id ?? todoId}`, { method: "PATCH", body: u.fields, hubId: u.hubId }),
  );
}

export function useAddSubtask(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (a: { hubId: number; title: string }) =>
    api(`/recordings/${todoId}/subtasks`, { method: "POST", body: { title: a.title }, hubId: a.hubId }),
  );
}

export function useTrashSubtask(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (a: { hubId: number; id: number }) =>
    api(`/recordings/${todoId}/subtasks/${a.id}`, { method: "DELETE", hubId: a.hubId }),
  );
}

export function useCommentTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (c: { hubId: number; html: string; noteVocale?: string | null }) =>
    api(`/recordings/${todoId}/comments`, { method: "POST", body: { body: c.html, ...(c.noteVocale ? { voice_note: c.noteVocale } : {}) }, hubId: c.hubId }),
  );
}

export function useFollowTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (s: { hubId: number; follow: boolean }) =>
    api(`/recordings/${todoId}/subscription`, { method: s.follow ? "POST" : "DELETE", hubId: s.hubId }),
  );
}

export function useMoveTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (m: { hubId: number; destinationId: number }) =>
    api(`/recordings/${todoId}/move`, { method: "PATCH", body: { destination_parent_id: m.destinationId }, hubId: m.hubId }),
  );
}

// Archiver ou restaurer la tâche (v1 « Archiver » du menu de la ligne) : POST /recordings/:id/archive|restore.
export function useArchiveTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (a: { hubId: number; archiver: boolean }) =>
    api(`/recordings/${todoId}/${a.archiver ? "archive" : "restore"}`, { method: "POST", hubId: a.hubId }),
  );
}

// « Tâche prioritaire » : POST pose, DELETE retire (la même bascule que « Mes tâches »).
export function useUpNextTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (u: { hubId: number; dedans: boolean }) =>
    api(`/recordings/${todoId}/up_next`, { method: u.dedans ? "POST" : "DELETE", hubId: u.hubId }),
  );
}

// « Ranger sous une tâche » : POST /todos/:id/nest { host_id }.
export function useNestTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (n: { hubId: number; hostId: number }) =>
    api(`/todos/${todoId}/nest`, { method: "POST", body: { host_id: n.hostId }, hubId: n.hubId }),
  );
}

export function useCopyTodo(projectId: Bucket, todoId: number) {
  return useGesture(projectId, todoId, (c: { hubId: number; destinationId: number; withComments: boolean }) =>
    api<{ id: number; project_id?: number; bucket?: { id: number } }>(`/recordings/${todoId}/copy`, {
      method: "POST",
      body: { destination_parent_id: c.destinationId, include_comments: c.withComments },
      hubId: c.hubId,
    }),
  );
}

// The trash: the page goes away, so only the lists that showed the to-do reload.
export function useTrashTodo(projectId: Bucket) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (t: { hubId: number; id: number }) => api(`/recordings/${t.id}`, { method: "DELETE", hubId: t.hubId }),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: projectTodosetKey(projectId) });
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      void client.invalidateQueries({ queryKey: homeQueryKey });
    },
  });
}
