import { useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/projects/:id/activity : le fil d'activité d'un projet, par
// tranches (app/models/activite_du_projet.rb, moteur v1 `ActivityDays`).

export type ActivityLink = { app: string } | { v1: string };

export type ActivityRow =
  | { genre: "geste"; id: string; acteur: string | null; texte: string }
  | { genre: "repli"; id: string; recording_id: number; texte: string; acteurs: string; lien: ActivityLink }
  | {
      genre: "objet";
      id: string;
      recording_id: number;
      titre: string | null;
      type: string;
      resume: string | null;
      acteurs: string | null;
      lien: ActivityLink;
    };

export type DayClocking = {
  total: number;
  total_label: string;
  lignes: { id: number; name: string; first_name: string; heures: number; heures_label: string }[];
};

export type ActivityDay = {
  date: string; // AAAA-MM-JJ
  suite: boolean; // la suite d'une journée commencée dans la tranche précédente
  silence: number; // jours pleins sans activité au-dessus de cette journée
  actifs: number;
  personnes: { id: number; name: string }[];
  pointage: DayClocking | null;
  lignes: ActivityRow[];
};

export type Cursor = { cursor_at: string; cursor_id: number; after_day: string };

export type ProjectActivity = {
  projet: { id: number; name: string; hub_id: number; kind: string; pole: PoleProject | null; archived: boolean };
  onglets: { messages: boolean; taches: boolean; documents: boolean };
  jours: ActivityDay[];
  suite: Cursor | null;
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
    getNextPageParam: (last) => last.suite ?? undefined,
  });
}
