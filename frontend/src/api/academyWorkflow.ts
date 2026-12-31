import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// L'onglet « Workflow » d'une session Academy (GET /my/academy/sessions/:id/workflow,
// v1 `participant_lists/workflows#show`). Garde de l'outil Formation : membre du
// projet, sans grant `academio`. Les gestes passent par les portes existantes
// /participant_lists/:id/workflow/… (403 `read_only_project` pour qui lit).

export type DueDateActions = { send_out: "send" | "retry" | null; shift_lines: boolean; pass: boolean; restore: boolean };

export type WorkflowDueDate = {
  id: number;
  kind: "task" | "email" | "event";
  kind_label: string;
  title: string;
  at_time: string;
  due_date: string | null;
  overdue: boolean;
  status: string;
  status_label: string;
  detail: string | null;
  shifted: string | null;
  remark: string | null;
  preview: { topic: string; body_html: string } | null;
  task_id: number | null;
  message_url: string | null;
  gestures: DueDateActions;
};

export type PageWorkflow = {
  id: number;
  reading: boolean;
  header: ApiSessionHeader;
  type: { name: string; workflow_url: string; subtitle: string } | null;
  launched_on: string | null;
  published_on: string | null;
  steps: { id: number; moment: string; title: string; created: string }[];
  checks: { key: string; label: string; ok: boolean }[];
  roles: { key: string; label: string; holder: string | null; chosen_id: number | null; default: string }[];
  people: { id: number; name: string }[];
  phases: { key: string; label: string; due_dates: WorkflowDueDate[] }[];
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);
const key = (id: string | undefined) => ["academy", "workflow", id] as const;

export function useWorkflow(id: string | undefined) {
  return useQuery({
    queryKey: key(id),
    queryFn: ({ signal }) =>
      api<{ academy_session_workflow: PageWorkflow }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/workflow`, { signal }).then(
        (r) => r.academy_session_workflow,
      ),
    enabled: valid(id),
    retry: false,
  });
}

export type WorkflowAction =
  | { gesture: "start" | "publish" }
  | { gesture: "roles"; roles: Record<string, string> }
  | { gesture: "deliver" | "skip" | "restore"; run: number }
  | { gesture: "shift"; run: number; days: number };

function call(listId: number, g: WorkflowAction) {
  const base = `/participant_lists/${listId}/workflow`;
  switch (g.gesture) {
    case "start":
    case "publish":
      return api(`${base}/${g.gesture}`, { method: "POST" });
    case "roles":
      return api(`${base}/roles`, { method: "PATCH", body: { roles: g.roles } });
    case "shift":
      return api(`${base}/runs/${g.run}/shift`, { method: "PATCH", body: { days: g.days } });
    default:
      return api(`${base}/runs/${g.run}/${g.gesture}`, { method: "POST" });
  }
}

// Rendre la relecture garde le geste « en cours » jusqu'à ce que l'onglet soit à
// jour : l'annonce et le focus portent alors sur la ligne relue.
export function useWorkflowAction(listId: number, id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: WorkflowAction) => call(listId, g),
    onSettled: () =>
      Promise.all([client.invalidateQueries({ queryKey: key(id) }), client.invalidateQueries({ queryKey: ["academy", "session", String(listId)] })]),
  });
}
