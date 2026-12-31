import { useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Cursor, ActivityRow, DayClocking } from "./projectActivity";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/hub/activity : le fil d'activité du hub, par tranches
// (app/models/hub_activity.rb, moteur v1 `ActivityDays`). Mêmes lignes que
// l'onglet « Activité » d'un projet, rangées par projet dans chaque journée.

export type HubActivityFilters = { project_id: number | null; person_id: number | null; q: string };

export type DayProject = { id: number; name: string; pole: PoleProject | null; starred: boolean; rows: ActivityRow[] };

export type HubDay = {
  date: string; // AAAA-MM-JJ
  more_available: boolean;
  silence: number;
  active: number;
  people: { id: number; name: string }[];
  clocking: DayClocking | null;
  projects: DayProject[];
};

export type HubActivity = {
  filters: HubActivityFilters;
  projects: { id: number; name: string; pole: PoleProject | null }[];
  people: { id: number; name: string }[];
  days: HubDay[];
  more_available: Cursor | null;
};

export function useHubActivity(filters: { project: string; person: string; q: string }) {
  return useInfiniteQuery<HubActivity>({
    queryKey: ["hub-activity", filters.project, filters.person, filters.q],
    initialPageParam: null,
    queryFn: ({ signal, pageParam }) => {
      const cursor = pageParam as Cursor | null;
      const params = new URLSearchParams();
      if (filters.project) params.set("project_id", filters.project);
      if (filters.person) params.set("person_id", filters.person);
      if (filters.q.trim()) params.set("q", filters.q.trim());
      if (cursor) {
        params.set("cursor_at", cursor.cursor_at);
        params.set("cursor_id", String(cursor.cursor_id));
        params.set("after_day", cursor.after_day);
      }
      const query = params.size ? `?${params}` : "";
      return api<{ hub_activity: HubActivity }>(`/my/hub/activity${query}`, { signal }).then((r) => r.hub_activity);
    },
    getNextPageParam: (last) => last.more_available ?? undefined,
  });
}
