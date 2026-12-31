import { useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/projects/:id/activity : le fil d'activité d'un projet, par
// tranches (app/models/project_activity.rb, moteur v1 `ActivityDays`).

export type ActivityLink = { app: string } | { v1: string };

export type ActivityRow =
  | { kind: "geste"; id: string; actor: string | null; text: string }
  | { kind: "repli"; id: string; recording_id: number; text: string; actors: string; link: ActivityLink }
  | {
      kind: "objet";
      id: string;
      recording_id: number;
      title: string | null;
      type: string;
      digest: string | null;
      actors: string | null;
      link: ActivityLink;
    };

export type DayClocking = {
  total: number;
  total_label: string;
  rows: { id: number; name: string; first_name: string; hours: number; hours_label: string }[];
};

export type ActivityDay = {
  date: string; // AAAA-MM-JJ
  more_available: boolean; // la suite d'une journée commencée dans la tranche précédente
  silence: number; // jours pleins sans activité au-dessus de cette journée
  active: number;
  people: { id: number; name: string }[];
  clocking: DayClocking | null;
  rows: ActivityRow[];
};

export type Cursor = { cursor_at: string; cursor_id: number; after_day: string };

export type ProjectActivity = {
  project: { id: number; name: string; hub_id: number; kind: string; pole: PoleProject | null; archived: boolean };
  tabs: { messages: boolean; tasks: boolean; documents: boolean };
  days: ActivityDay[];
  more_available: Cursor | null;
};

export function useProjectActivity(id: number) {
  return useInfiniteQuery<ProjectActivity>({
    queryKey: ["project-activity", id],
    enabled: Number.isInteger(id) && id > 0,
    initialPageParam: null,
    queryFn: ({ signal, pageParam }) => {
      const cursor = pageParam as Cursor | null;
      const query = cursor
        ? `?${new URLSearchParams({ cursor_at: cursor.cursor_at, cursor_id: String(cursor.cursor_id), after_day: cursor.after_day })}`
        : "";
      return api<{ project_activity: ProjectActivity }>(`/my/projects/${id}/activity${query}`, { signal }).then((r) => r.project_activity);
    },
    getNextPageParam: (last) => last.more_available ?? undefined,
  });
}
