import { useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Cursor, ActivityRow, DayClocking } from "./projectActivity";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/hub/activity : le fil d'activité du hub, par tranches
// (app/models/activite_du_hub.rb, moteur v1 `ActivityDays`). Mêmes lignes que
// l'onglet « Activité » d'un projet, rangées par projet dans chaque journée.

export type HubActivityFilters = { project_id: number | null; person_id: number | null; q: string };

export type DayProject = { id: number; name: string; pole: PoleProject | null; starred: boolean; lignes: ActivityRow[] };

export type HubDay = {
  date: string; // AAAA-MM-JJ
  suite: boolean;
  silence: number;
  actifs: number;
  personnes: { id: number; name: string }[];
  pointage: DayClocking | null;
  projets: DayProject[];
};

export type HubActivity = {
  filtres: HubActivityFilters;
  projets: { id: number; name: string; pole: PoleProject | null }[];
  personnes: { id: number; name: string }[];
  jours: HubDay[];
  suite: Cursor | null;
};

export function useHubActivity(filters: { projet: string; personne: string; q: string }) {
  return useInfiniteQuery<HubActivity>({
    queryKey: ["hub-activity", filters.projet, filters.personne, filters.q],
    initialPageParam: null,
    queryFn: ({ signal, pageParam }) => {
      const cursor = pageParam as Cursor | null;
      const params = new URLSearchParams();
      if (filters.projet) params.set("project_id", filters.projet);
      if (filters.personne) params.set("person_id", filters.personne);
      if (filters.q.trim()) params.set("q", filters.q.trim());
      if (cursor) {
        params.set("cursor_at", cursor.cursor_at);
        params.set("cursor_id", String(cursor.cursor_id));
        params.set("after_day", cursor.after_day);
      }
      const query = params.size ? `?${params}` : "";
      return api<{ hub_activity: HubActivity }>(`/my/hub/activity${query}`, { signal }).then((r) => r.hub_activity);
    },
    getNextPageParam: (last) => last.suite ?? undefined,
  });
}
