import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// L'onglet « Workflow » d'une session Academy (GET /my/academy/sessions/:id/workflow,
// v1 `participant_lists/workflows#show`). Garde de l'outil Formation : membre du
// projet, sans grant `academio`. Les gestes passent par les portes existantes
// /participant_lists/:id/workflow/… (403 `read_only_project` pour qui lit).

export type DueDateActions = { send_out: "send" | "retry" | null; shift_lines: boolean; pass: boolean; retablir: boolean };

export type WorkflowDueDate = {
  id: number;
  genre: "task" | "email" | "event";
  kind_label: string;
  titre: string;
  at_time: string;
  echeance: string | null;
  en_retard: boolean;
  statut: string;
  status_label: string;
  detail: string | null;
  shifted: string | null;
  remark: string | null;
  apercu: { sujet: string; body_html: string } | null;
  task_id: number | null;
  message_url: string | null;
  gestes: DueDateActions;
};

export type PageWorkflow = {
  id: number;
  lecture: boolean;
  entete: ApiSessionHeader;
  type: { nom: string; workflow_url: string; subtitle: string } | null;
  launched_on: string | null;
  published_on: string | null;
  etapes: { id: number; moment: string; titre: string; cree: string }[];
  checks: { cle: string; libelle: string; ok: boolean }[];
  roles: { cle: string; libelle: string; holder: string | null; chosen_id: number | null; defaut: string }[];
  personnes: { id: number; nom: string }[];
  phases: { cle: string; libelle: string; echeances: WorkflowDueDate[] }[];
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
  | { geste: "start" | "publish" }
  | { geste: "roles"; roles: Record<string, string> }
  | { geste: "deliver" | "skip" | "restore"; run: number }
  | { geste: "shift"; run: number; jours: number };

function call(listId: number, g: WorkflowAction) {
  const base = `/participant_lists/${listId}/workflow`;
  switch (g.geste) {
    case "start":
    case "publish":
      return api(`${base}/${g.geste}`, { method: "POST" });
    case "roles":
      return api(`${base}/roles`, { method: "PATCH", body: { roles: g.roles } });
    case "shift":
      return api(`${base}/runs/${g.run}/shift`, { method: "PATCH", body: { days: g.jours } });
    default:
      return api(`${base}/runs/${g.run}/${g.geste}`, { method: "POST" });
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
