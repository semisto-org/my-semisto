import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Person } from "./meetings";

// The collective's register of decisions (GET /decisions): every meeting this
// person sees, each decision once. `id` is null for a line that only exists in
// the minutes: writing on it records it first (`minutes_line` ties the two).
export type Decision = {
  id: number | null;
  key: string;
  subject: string;
  outcome: string | null;
  minutes_line: string | null;
  recording_id: number;
  meeting: string;
  meeting_type_id: number | null;
  meeting_type: string | null;
  date: string;
  pole_id: number | null;
  pole: string | null;
  pole_key: string | null;
  own_pole_id: number | null;
  meeting_pole: string | null;
  owner_id: number | null;
  owner: string | null;
  // Both null: replaced by a decision this person cannot see.
  superseded_by: { id: number | null; subject: string | null } | null;
  can_write: boolean;
};
export type DecisionRegister = { decisions: Decision[]; poles: Person[]; people: Person[]; meeting_types: Person[] };

const KEY = ["decisions"];

export function useDecisions() {
  return useQuery({ queryKey: KEY, queryFn: ({ signal }) => api<DecisionRegister>("/decisions", { signal }), retry: false });
}

export type DecisionChange = {
  subject?: string;
  outcome?: string | null;
  owner_id?: number | null;
  pole_id?: number | null;
  superseded_by_id?: number | null;
  dismissed?: boolean;
};

// Recorded already: changed in place. Only in the minutes: recorded with the change.
export async function writeDecision(d: Decision, change: DecisionChange): Promise<number> {
  const path = `/recordings/${d.recording_id}/meeting_decisions`;
  const r = d.id
    ? await api<{ meeting_decision: { id: number } }>(`${path}/${d.id}`, { method: "PATCH", body: change })
    : await api<{ meeting_decision: { id: number } }>(path, {
        method: "POST",
        body: { subject: d.subject, outcome: d.outcome, minutes_line: d.minutes_line, ...change },
      });
  return r.meeting_decision.id;
}

function useWrite<V, R>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => Promise.all([client.invalidateQueries({ queryKey: KEY }), client.invalidateQueries({ queryKey: ["meetings"] })]),
  });
}

// `replacement`: the decision that replaced it, recorded first when it only
// exists in the minutes; null for none, undefined to leave it as it is.
export const useSaveDecision = () =>
  useWrite(async ({ d, change, replacement }: { d: Decision; change: DecisionChange; replacement: Decision | null | undefined }) =>
    writeDecision(d, replacement === undefined ? change : { ...change, superseded_by_id: replacement ? (replacement.id ?? (await writeDecision(replacement, {}))) : null }),
  );

export const useDismissDecision = () => useWrite((d: Decision) => writeDecision(d, { dismissed: true }));
export const useRestoreDecision = () =>
  useWrite(({ d, id }: { d: Decision; id: number }) =>
    d.id
      ? api(`/recordings/${d.recording_id}/meeting_decisions/${id}`, { method: "PATCH", body: { dismissed: false } })
      : api(`/recordings/${d.recording_id}/meeting_decisions/${id}`, { method: "DELETE" }),
  );
