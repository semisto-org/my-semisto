import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/home, l'accueil unique (app/models/accueil/personnel.rb).
// Un bloc sans contenu vaut null : l'écran ne le montre pas.

export type HomeTask = {
  id: number;
  title: string;
  type: string;
  due_on: string | null;
  project: string | null;
  project_id: number | null;
  hub_id: number;
  prioritaire: boolean;
};

export type HomeMention = {
  id: number;
  actor: string | null;
  recording_id: number | null;
  title: string | null;
  created_at: string;
  hub_id: number;
};

export type HomeEvent = {
  id: number;
  title: string;
  starts_at: string;
  ends_at: string | null;
  all_day: boolean;
  cancelled: boolean;
  location: string | null;
  project: string | null;
  project_id: number | null;
  hub_id: number;
};

export type HomeProject = { id: number; name: string; hub_id: number; evenements: number; dernier: string | null };

export type Home = {
  date: string;
  hubs: { id: number; name: string }[];
  agir: {
    messages_non_lus: number;
    messages_directs: number;
    taches_du_jour: HomeTask[];
    taches_pour_aujourdhui: number;
    taches_en_retard: number;
    taches_ouvertes: number;
    autres_taches: number;
    mentions: HomeMention[];
    mentions_non_lues: number;
  } | null;
  semaine: HomeEvent[] | null;
  projets: { a_bouge: HomeProject[]; total: number } | null;
  hub: { recording_id: number; titre: string; auteur: string | null; publie_le: string; hub_id: number | null } | null;
  toi: { semos_cents: number } | null;
};

export const homeQueryKey = ["home"] as const;

export function useHome() {
  return useQuery({
    queryKey: homeQueryKey,
    queryFn: ({ signal }) => api<{ home: Home }>("/home", { signal }).then((r) => r.home),
    staleTime: 60 * 1000,
  });
}
