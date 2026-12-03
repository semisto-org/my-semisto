import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects/:id/retrospectives and .../retrospectives/:retroId:
// the « Rétrospective » tool of a project, resolved in the project's hub
// (app/models/project_retrospectives_page.rb). Every gesture goes through the
// existing doors (POST /recordings, PATCH /recordings/:id), where the model
// holds the rules of the template, in the project's hub.

export type Person = { id: number; name: string };

export type RetroKind = "end_of_project" | "follow_up";

export type RetroSummary = {
  id: number;
  title: string;
  kind: RetroKind;
  kind_label: string;
  held_on: string | null;
  held_on_label: string | null;
  facilitator: Person | null;
};

type Header = {
  project: { id: number; name: string; hub_id: number; writable: boolean };
  board: { id: number; title: string };
  members: Person[];
};

export type RetrospectivesPage = Header & {
  boards: { id: number; title: string }[];
  retrospectives: (RetroSummary & { notes_count: number; actions_count: number; creator: string | null; created_at: string })[];
  kinds: { value: RetroKind; label: string; default_title: string }[];
  default_held_on: string;
};

export type RetroStep = "prep" | "observations" | "timeline" | "aar" | "kiss" | "decisions" | "follow";

export type RetroNote = { id: number; kind: string; text: string; author: string | null; mine: boolean; votes_count: number; voted: boolean };

export type RetroAction = { id: number; title: string; completed: boolean; assignees: string[]; due_on: string | null; due_on_label: string | null };

export type Grid = Record<string, Record<string, string>>;

export type Retrospective = RetroSummary & {
  steps: RetroStep[];
  project_sheet: Grid;
  client_rating: string;
  client_liked: string;
  client_wished: string;
  key_moments: string;
  tensions: string;
  aar: Grid;
  checklist: Record<string, boolean>;
  follow_up_on: string | null;
  follow_up_observations: Record<string, string>;
  notes: RetroNote[];
  votes_left: number;
  votes_per_person: number;
  max_actions: number;
  actions: RetroAction[];
  actions_list: { id: number; title: string } | null;
};

export type RetrospectivePage = Header & { retrospective: Retrospective };

const valid = (n: number) => Number.isInteger(n) && n > 0;
const query = (boardId: number | null) => (boardId ? `?board_id=${boardId}` : "");

export const retrospectivesKey = (projectId: number) => ["project-retrospectives", projectId] as const;
export const retrospectiveKey = (projectId: number, retroId: number) => ["project-retrospectives", projectId, "retro", retroId] as const;

export function useRetrospectives(projectId: number, boardId: number | null) {
  return useQuery<RetrospectivesPage>({
    queryKey: [...retrospectivesKey(projectId), boardId],
    queryFn: ({ signal }) =>
      api<{ project_retrospectives: RetrospectivesPage }>(`/my/projects/${projectId}/retrospectives${query(boardId)}`, { signal }).then(
        (r) => r.project_retrospectives,
      ),
    enabled: valid(projectId),
  });
}

export function useRetrospective(projectId: number, retroId: number, boardId: number | null) {
  return useQuery<RetrospectivePage>({
    queryKey: [...retrospectiveKey(projectId, retroId), boardId],
    queryFn: ({ signal }) =>
      api<{ project_retrospective: RetrospectivePage }>(`/my/projects/${projectId}/retrospectives/${retroId}${query(boardId)}`, { signal }).then(
        (r) => r.project_retrospective,
      ),
    enabled: valid(projectId) && valid(retroId),
  });
}

export type NewRetrospective = { title: string; kind: RetroKind; held_on: string; facilitator_id: number | null };

// « Créer la rétrospective »: the retro is born under the tool's root, its
// project sheet prefilled by the model (`Retrospective.start!`).
export function useCreateRetrospective(projectId: number, hubId: number, boardId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (r: NewRetrospective) =>
      api<{ recording: { id: number } }>("/recordings", {
        method: "POST",
        hubId,
        body: { type: "Retrospective", project_id: projectId, parent_id: boardId, ...r, facilitator_id: r.facilitator_id ?? "" },
      }),
    onSettled: () => client.invalidateQueries({ queryKey: retrospectivesKey(projectId) }),
  });
}

// One field (or a few) of the template, saved as it is written, like the v1
// autosave. The keys the model does not know are ignored by it.
export type RetroFields = Partial<{
  title: string;
  held_on: string;
  facilitator_id: number | "";
  client_rating: string;
  client_liked: string;
  client_wished: string;
  key_moments: string;
  tensions: string;
  follow_up_on: string;
  project_sheet: Grid;
  aar: Grid;
  checklist: Record<string, boolean>;
  follow_up_observations: Record<string, string>;
}>;

export function useSaveRetrospective(projectId: number, retroId: number, hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (fields: RetroFields) => api(`/recordings/${retroId}`, { method: "PATCH", hubId, body: fields }),
    // The page is reread (its header shows the date and the facilitator, a step
    // left and reopened shows what was saved); a field being typed keeps its
    // own text. The list is reread on its next visit.
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: retrospectivesKey(projectId), refetchType: "none" });
      return client.invalidateQueries({ queryKey: retrospectiveKey(projectId, retroId) });
    },
  });
}
