import { useMutation, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { projectTodosetKey } from "./projectTodoset";
import { projectTodolistKey, type ProjectTodolist } from "./projectTodolist";
import { COLLECTIVE } from "../pages/project/taskBucket";

// What only a list of the hub's « Tâches » section has: being a mini-project (an
// objective, someone responsible, an end), being kept to some groups, and its files.
//   · POST   /my/hub_tasks/todolists ;
//   · PATCH  /my/hub_tasks/todolists/:id, each key on its own ;
//   · POST   /my/hub_tasks/todolists/:id/files { signed_ids } ;
//   · DELETE /my/hub_tasks/todolists/:id/files/:file_id.
// Each answers the page of the list; its name and description keep their own door.

export type ListFields = {
  mini_project?: boolean;
  objective?: string | null;
  responsible_id?: number | null;
  ends_on?: string | null;
  group_ids?: number[];
};

type Answer = { project_todolist: ProjectTodolist };

function useHubList<V>(call: (v: V) => Promise<Answer>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: V) => call(v).then((r) => r.project_todolist),
    onSuccess: (page) => {
      client.setQueryData(projectTodolistKey(COLLECTIVE, page.list.id), page);
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      void client.invalidateQueries({ queryKey: homeQueryKey });
      return client.invalidateQueries({ queryKey: projectTodosetKey(COLLECTIVE) });
    },
  });
}

export function useCreateHubList(hubId: number) {
  return useHubList((l: ListFields & { title: string }) => api<Answer>("/my/hub_tasks/todolists", { method: "POST", body: l, hubId }));
}

export function useUpdateHubList(hubId: number, id: number) {
  return useHubList((l: ListFields) => api<Answer>(`/my/hub_tasks/todolists/${id}`, { method: "PATCH", body: l, hubId }));
}

export function useAddListFiles(hubId: number, id: number) {
  return useHubList((signed_ids: string[]) => api<Answer>(`/my/hub_tasks/todolists/${id}/files`, { method: "POST", body: { signed_ids }, hubId }));
}

export function useRemoveListFile(hubId: number, id: number) {
  return useHubList((fileId: number) => api<Answer>(`/my/hub_tasks/todolists/${id}/files/${fileId}`, { method: "DELETE", hubId }));
}
