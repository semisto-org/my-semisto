import { useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Curseur, LigneActivite, PointageDuJour } from "./projectActivity";
import type { PoleProjet } from "./myProjects";

// GET /api/v1/my/hub/activity : le fil d'activité du hub, par tranches
// (app/models/activite_du_hub.rb, moteur v1 `ActivityDays`). Mêmes lignes que
// l'onglet « Activité » d'un projet, rangées par projet dans chaque journée.

export type FiltresActiviteHub = { project_id: number | null; person_id: number | null; q: string };

export type ProjetDuJour = { id: number; name: string; pole: PoleProjet | null; starred: boolean; lignes: LigneActivite[] };

export type JourDuHub = {
  date: string; // AAAA-MM-JJ
  suite: boolean;
  silence: number;
  actifs: number;
  personnes: { id: number; name: string }[];
  pointage: PointageDuJour | null;
  projets: ProjetDuJour[];
};

export type ActiviteDuHub = {
  filtres: FiltresActiviteHub;
  projets: { id: number; name: string; pole: PoleProjet | null }[];
  personnes: { id: number; name: string }[];
  jours: JourDuHub[];
  suite: Curseur | null;
};

export function useActiviteDuHub(filtres: { projet: string; personne: string; q: string }) {
  return useInfiniteQuery<ActiviteDuHub>({
    queryKey: ["hub-activity", filtres.projet, filtres.personne, filtres.q],
    initialPageParam: null,
    queryFn: ({ signal, pageParam }) => {
      const curseur = pageParam as Curseur | null;
      const params = new URLSearchParams();
      if (filtres.projet) params.set("project_id", filtres.projet);
      if (filtres.personne) params.set("person_id", filtres.personne);
      if (filtres.q.trim()) params.set("q", filtres.q.trim());
      if (curseur) {
        params.set("cursor_at", curseur.cursor_at);
        params.set("cursor_id", String(curseur.cursor_id));
        params.set("after_day", curseur.after_day);
      }
      const query = params.size ? `?${params}` : "";
      return api<{ hub_activity: ActiviteDuHub }>(`/my/hub/activity${query}`, { signal }).then((r) => r.hub_activity);
    },
    getNextPageParam: (derniere) => derniere.suite ?? undefined,
  });
}
