import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { bucketApi } from "../pages/project/taskBucket";

// L'onglet « Tâches » d'un projet : GET /api/v1/my/projects/:id/todoset
// (app/models/project_tasks.rb). Le projet est pris dans n'importe lequel de
// mes hubs ; les gestes passent par les portes existantes, avec le hub du
// projet en X-Hub-Id, comme « Mes tâches » (api/myTasks.ts).

export type ProjectTask = {
  id: number;
  title: string;
  completed: boolean;
  due_on: string | null;
  completable: boolean;
  // Une série porte ↻ à la place de la case ; une occurrence mène à sa série.
  recurrence: { role: "series" | "instance"; label: string | null; series_id: number | null } | null;
  assignees: { id: number; name: string }[];
  subtasks: { total: number; done: number } | null;
  comments: number;
  notes: boolean;
  // La liste d'une activité Academy : posée par son workflow, ou décidée en réunion (`on`, le jour de la réunion).
  origin?: { kind: "workflow" | "meeting"; on: string | null } | null;
  // A done task of the hub's « Tâches » section: the group (step) it was done in, if any.
  group_id?: number | null;
};

export type TaskGroup = { id: number; title: string; tasks: ProjectTask[] };

export type TaskList = {
  id: number;
  title: string;
  description: string | null;
  finished: boolean;
  tasks: ProjectTask[];
  groups: TaskGroup[];
  completed: ProjectTask[];
  // The hub's « Tâches » section only: a list can be a mini-project (its steps are its groups) and be kept to some groups.
  mini_project?: boolean;
  objective?: string | null;
  ends_on?: string | null;
  responsible?: { id: number; name: string } | null;
  access_groups?: { id: number; name: string }[];
};

export type TodosetProject = {
  id: number;
  title: string;
  // « Afficher les listes terminées », retenu par personne et par outil (v1 #792).
  shown_finished_lists: boolean;
  free: { list_id: number | null; tasks: ProjectTask[]; completed: ProjectTask[] };
  lists: TaskList[];
  // « Déplacer… » de la page : les projets où j'écris (vide en lecture seule).
  destinations?: { id: number; name: string; hq: boolean }[];
  // Le « Filtrer… » en vigueur (v1 : sous un filtre, les listes terminées ne se replient plus).
  filter?: string | null;
  // « Me notifier quand des tâches sont ajoutées » : mon abonnement à l'outil (v1 ISC-890).
  subscriber?: boolean;
  // Les gestes groupés (v1 #791), vides en lecture seule : les personnes à assigner, les listes et groupes où ranger un lot.
  people?: { id: number; name: string }[];
  targets?: { id: number; title: string; list: string | null }[];
  // La page d'une liste : les autres listes de l'outil dont elle peut devenir un groupe.
  other_lists?: { id: number; title: string }[];
};

export type ProjectHeader = {
  id: number;
  name: string;
  hub_id: number;
  archived: boolean;
  read_only: boolean;
  // La section « Tâches » du collectif (hors projet) plutôt que l'onglet d'un projet.
  collective?: boolean;
  tools: { messages?: number | null; documents?: number | null };
};

export type ProjectTasks = { date: string; project: ProjectHeader; todoset: TodosetProject | null };

export const projectTodosetKey = (id: string | number) => ["project-todoset", String(id)] as const;

// `q` : le « Filtrer… » de la v1 (titre et corps des tâches, accents ignorés), fait au serveur ; changer de filtre garde l'écran monté.
export function useProjectTasks(id: string, q = "") {
  const filter = q.trim();
  return useQuery<ProjectTasks>({
    queryKey: [...projectTodosetKey(id), "filtre", filter],
    queryFn: ({ signal }) =>
      api<{ project_todoset: ProjectTasks }>(`${bucketApi(id)}/todoset${filter ? `?q=${encodeURIComponent(filter)}` : ""}`, { signal }).then((r) => r.project_todoset),
    placeholderData: keepPreviousData,
  });
}

// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que l'onglet soit rechargé : le focus se pose alors sur la liste à jour.
function useAction<V, R = unknown>(id: string, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      void client.invalidateQueries({ queryKey: homeQueryKey });
      // L'onglet Tâches de l'Academy montre les mêmes outils, projet par projet.
      return Promise.all([
        client.invalidateQueries({ queryKey: projectTodosetKey(id) }),
        client.invalidateQueries({ queryKey: ["academy", "taches"] }),
      ]);
    },
  });
}

export function useCheckTask(projectId: string) {
  return useAction(projectId, (t: { id: number; hubId: number; done: boolean }) =>
    api(`/recordings/${t.id}`, { method: "PATCH", body: { completed: t.done }, hubId: t.hubId }),
  );
}

// Une liste ou un groupe : POST /todolists/:id/todos. Une tâche libre :
// POST /todosets/:id/todos (la liste système naît au premier jet).
export type Container = { kind: "liste"; id: number } | { kind: "libre"; todosetId: number };

// Où naît la tâche dans son conteneur : en tête (v1 « Insérer une tâche » du menu de la liste, `at_top`)
// ou sous une tâche (v1 `apres`) ; sans position, en fin de conteneur.
export type AdditionPosition = { header: true } | { after: number };

export function useAddTask(projectId: string) {
  return useAction(projectId, (a: { container: Container; title: string; hubId: number; position?: AdditionPosition }) =>
    api<{ recording?: { id: number } }>(a.container.kind === "liste" ? `/todolists/${a.container.id}/todos` : `/todosets/${a.container.todosetId}/todos`, {
      method: "POST",
      body: { title: a.title, ...(a.position && "header" in a.position ? { at_top: true } : {}), ...(a.position && "after" in a.position ? { after: a.position.after } : {}) },
      hubId: a.hubId,
    }),
  );
}

// « Afficher les listes terminées » : le choix de la personne pour cet outil (v1 #792),
// retenu côté serveur (PATCH /my/projects/:id/todoset ; la clé est fixée par le serveur).
export function useRetainFinishedLists(projectId: string) {
  return useAction(projectId, (a: { shown: boolean; hubId: number }) =>
    api(`${bucketApi(projectId)}/todoset`, { method: "PATCH", body: { shown_finished_lists: a.shown }, hubId: a.hubId }),
  );
}

// Archiver un groupe (v1 « Archiver » du menu du groupe) : POST /recordings/:id/archive.
export function useArchiveGroup(projectId: string) {
  return useAction(projectId, (a: { groupId: number; hubId: number }) => api(`/recordings/${a.groupId}/archive`, { method: "POST", hubId: a.hubId }));
}

// ── Organiser l'outil : groupes, ordre, déplacement (v1 `todo_groups`,
// `todolists#reorder`, `todosets#move`) ──────────────────────────────────────
//   · POST  /todolists/:id/todo_groups { title } : un groupe naît dans sa liste ;
//   · PATCH /todo_groups/:id { title } : le renommer ;
//   · PATCH /todolists/:id/todo_groups/reorder { order: [{ id, position }] } ;
//   · PATCH /todosets/:id/todolists/reorder { order: [{ id, position }] } : l'ordre
//     COMPLET des listes de l'outil ;
//   · POST  /todosets/:id/move { target_project_id } : toutes les listes (et les
//     tâches libres) vers un autre projet.

export function useAddGroup(projectId: string) {
  return useAction(projectId, (a: { listId: number; title: string; hubId: number }) =>
    api<{ recording: { id: number } }>(`/todolists/${a.listId}/todo_groups`, { method: "POST", body: { title: a.title }, hubId: a.hubId }),
  );
}

export function useRenameGroup(projectId: string) {
  return useAction(projectId, (a: { groupId: number; title: string; hubId: number }) =>
    api(`/todo_groups/${a.groupId}`, { method: "PATCH", body: { title: a.title }, hubId: a.hubId }),
  );
}

// Une liste devient un groupe d'une autre liste de l'outil (POST /todolists/:id/demote),
// un groupe devient une liste (POST /todo_groups/:id/promote). Même recording : tâches,
// commentaires et historique suivent.
export function useTransformInGroup(projectId: string) {
  return useAction(projectId, (a: { listId: number; cibleId: number; hubId: number }) =>
    api(`/todolists/${a.listId}/demote`, { method: "POST", body: { target_todolist_id: a.cibleId }, hubId: a.hubId }),
  );
}

export function usePromoteGroup(projectId: string) {
  return useAction(projectId, (a: { groupId: number; hubId: number }) => api(`/todo_groups/${a.groupId}/promote`, { method: "POST", hubId: a.hubId }));
}

const order = (ids: number[]) => ids.map((id, position) => ({ id, position }));

export function useOrderLists(projectId: string) {
  return useAction(projectId, (a: { todosetId: number; ids: number[]; hubId: number }) =>
    api(`/todosets/${a.todosetId}/todolists/reorder`, { method: "PATCH", body: { order: order(a.ids) }, hubId: a.hubId }),
  );
}

export function useOrderGroups(projectId: string) {
  return useAction(projectId, (a: { listId: number; ids: number[]; hubId: number }) =>
    api(`/todolists/${a.listId}/todo_groups/reorder`, { method: "PATCH", body: { order: order(a.ids) }, hubId: a.hubId }),
  );
}

// Le glisser-déposer des tâches (ISC-613) : l'ordre COMPLET des tâches à faire du
// conteneur d'arrivée (liste ou groupe) ; une tâche venue d'ailleurs y est d'abord déménagée.
export function useOrderTasks(projectId: string) {
  return useAction(projectId, (a: { containerId: number; ids: number[]; hubId: number }) =>
    api(`/todolists/${a.containerId}/todos/reorder`, { method: "PATCH", body: { order: order(a.ids) }, hubId: a.hubId }),
  );
}

export function useMoveTool(projectId: string) {
  return useAction(projectId, (a: { todosetId: number; target: number; hubId: number }) =>
    api<{ moved: boolean; target_project_id: number; todoset_id: number | null }>(`/todosets/${a.todosetId}/move`, {
      method: "POST",
      body: { target_project_id: a.target },
      hubId: a.hubId,
    }),
  );
}

// Le nouvel ordre quand `id` monte ou descend d'un cran parmi les éléments
// VISIBLES (une liste terminée repliée n'est pas un cran). Les autres gardent leur
// place relative : `null` si `id` est déjà au bout.
export function moveInOrder(all: number[], visible: number[], id: number, to: "haut" | "bas"): number[] | null {
  const i = visible.indexOf(id);
  const neighbour = visible[to === "haut" ? i - 1 : i + 1];
  if (i < 0 || neighbour === undefined) return null;
  const without = all.filter((x) => x !== id);
  const j = without.indexOf(neighbour);
  without.splice(to === "haut" ? j : j + 1, 0, id);
  return without;
}

// ── Les gestes de l'outil : « Me notifier… » (v1 ISC-890) et les gestes groupés (v1 #791) ──────────────────────────
//   · POST/DELETE /recordings/:todosetId/subscription : mon abonnement aux ajouts de l'outil ;
//   · POST /todosets/:id/todos/bulk { bulk_action, ids, assignee_ids, due_on, days, target_id, confirmed }.

export function useToolSubscription(projectId: string) {
  return useAction(projectId, (a: { todosetId: number; suivre: boolean; hubId: number }) =>
    api(`/recordings/${a.todosetId}/subscription`, { method: a.suivre ? "POST" : "DELETE", hubId: a.hubId }),
  );
}

export type GroupAction = "assign" | "due" | "shift" | "move" | "archive" | "trash";
export type GroupResult = { bulk_action: GroupAction; count: number; absent_assignees: { id: number; name: string; back_on: string | null }[] };

export function useGroupAction(projectId: string) {
  return useAction(projectId, (a: { todosetId: number; hubId: number; action: GroupAction; ids: number[]; person?: number; due_date?: string; days?: number; target?: number }) =>
    api<GroupResult>(`/todosets/${a.todosetId}/todos/bulk`, {
      method: "POST",
      hubId: a.hubId,
      body: {
        bulk_action: a.action,
        ids: a.ids,
        ...(a.person ? { assignee_ids: [a.person] } : {}),
        ...(a.due_date ? { due_on: a.due_date } : {}),
        ...(a.days !== undefined ? { days: a.days } : {}),
        ...(a.target ? { target_id: a.target } : {}),
        ...(a.action === "trash" ? { confirmed: true } : {}),
      },
    }),
  );
}

// Le compte rendu de la v1 (`flash.todos.bulk_*`) : il dit COMBIEN de tâches ont bougé, un lot où certaines n'avaient pas
// d'échéance en décale moins qu'on n'en avait cochées, et il faut le voir.
export function minutes(action: GroupAction, n: number): string {
  const s = n > 1 ? "s" : "";
  switch (action) {
    case "assign":
      return n === 0 ? "Aucune tâche réassignée." : `${n} tâche${s} réassignée${s}.`;
    case "due":
      return n === 0 ? "Aucune échéance posée." : `Échéance posée sur ${n} tâche${s}.`;
    case "shift":
      return n === 0 ? "Aucune tâche décalée : les tâches sans échéance ne bougent pas." : `${n} tâche${s} décalée${s}.`;
    case "move":
      return n === 0 ? "Aucune tâche déplacée." : `${n} tâche${s} déplacée${s}.`;
    case "archive":
      return n === 0 ? "Aucune tâche archivée." : `${n} tâche${s} archivée${s}.`;
    case "trash":
      return n === 0 ? "Aucune tâche mise à la corbeille." : `${n} tâche${s} mise${s} à la corbeille.`;
  }
}
