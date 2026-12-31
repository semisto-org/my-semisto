import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// The « Déroulement » tab of an Academy session (GET /my/academy/sessions/:id/program):
// its programme, one entry per calendar day of the session, each with its moments.
// Written through /projects/:id/program_items and /projects/:id/program.

export type ProgramItem = {
  id: number;
  day: string;
  // « HH:MM »; none for something that holds all day.
  starts: string | null;
  ends: string | null;
  title: string;
  details_html: string | null;
  details_source: string;
  facilitator_ids: number[];
  facilitators: string[];
};

export type ProgramDay = {
  date: string;
  // False when the dates of the session moved and left moments behind.
  in_session: boolean;
  class_sessions: { id: number; title: string; url: string; day_program_html: string | null }[];
  items: ProgramItem[];
};

export type SessionProgram = {
  id: number;
  project_id: number;
  header: ApiSessionHeader;
  writable: boolean;
  shared: boolean;
  overview_url: string;
  days: ProgramDay[];
  facilitator_candidates: { id: number; name: string }[];
};

// What the member side receives, once the team shares it.
export type SharedProgram = {
  days: { date: string; items: Pick<ProgramItem, "id" | "starts" | "ends" | "title" | "details_html" | "facilitators">[] }[];
};

const key = (id: string | undefined) => ["academy", "session", String(id ?? ""), "program"];

export function useSessionProgram(id: string | undefined) {
  return useQuery({
    queryKey: key(id),
    queryFn: ({ signal }) => api<{ academy_session_program: SessionProgram }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/program`, { signal }).then((r) => r.academy_session_program),
    enabled: Boolean(id),
  });
}

export type ProgramItemInput = { day: string; starts: string; ends: string; title: string; details: string; facilitator_ids: number[] };

export type ProgramChange =
  | { action: "create"; input: ProgramItemInput }
  | { action: "update"; id: number; input: ProgramItemInput }
  | { action: "remove"; id: number }
  | { action: "share"; shared: boolean }
  | { action: "move_day"; from: string; to: string };

export function useProgramChange(program: SessionProgram) {
  const client = useQueryClient();
  const base = `/projects/${program.project_id}`;
  return useMutation({
    mutationFn: (c: ProgramChange) => {
      switch (c.action) {
        case "create":
          return api<unknown>(`${base}/program_items`, { method: "POST", body: c.input });
        case "update":
          return api<unknown>(`${base}/program_items/${c.id}`, { method: "PATCH", body: c.input });
        case "remove":
          return api<unknown>(`${base}/program_items/${c.id}`, { method: "DELETE" });
        case "share":
          return api<unknown>(`${base}/program`, { method: "PATCH", body: { shared: c.shared } });
        case "move_day":
          return api<unknown>(`${base}/program/move_day`, { method: "POST", body: { from: c.from, to: c.to } });
      }
    },
    // Waited for: the drawer closes on a list that already shows the change.
    onSuccess: () => client.invalidateQueries({ queryKey: key(String(program.id)) }),
  });
}
