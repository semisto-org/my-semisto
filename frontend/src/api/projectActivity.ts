import { useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProjet } from "./myProjects";

// GET /api/v1/my/projects/:id/activity : le fil d'activité d'un projet, par
// tranches (app/models/activite_du_projet.rb, moteur v1 `ActivityDays`).

export type LienActivite = { app: string } | { v1: string };

export type LigneActivite =
  | { genre: "geste"; id: string; acteur: string | null; texte: string }
  | { genre: "repli"; id: string; recording_id: number; texte: string; acteurs: string; lien: LienActivite }
  | {
      genre: "objet";
      id: string;
      recording_id: number;
      titre: string | null;
      type: string;
      resume: string | null;
      acteurs: string | null;
      lien: LienActivite;
    };

export type PointageDuJour = {
  total: number;
  total_label: string;
  lignes: { id: number; name: string; first_name: string; heures: number; heures_label: string }[];
};

export type JourActivite = {
  date: string; // AAAA-MM-JJ
  suite: boolean; // la suite d'une journée commencée dans la tranche précédente
  silence: number; // jours pleins sans activité au-dessus de cette journée
  actifs: number;
  personnes: { id: number; name: string }[];
  pointage: PointageDuJour | null;
  lignes: LigneActivite[];
};

export type Curseur = { cursor_at: string; cursor_id: number; after_day: string };

export type ActiviteDuProjet = {
  projet: { id: number; name: string; hub_id: number; kind: string; pole: PoleProjet | null; archived: boolean };
  onglets: { messages: boolean; taches: boolean; documents: boolean };
  jours: JourActivite[];
  suite: Curseur | null;
};

export function useActiviteDuProjet(id: number) {
  return useInfiniteQuery<ActiviteDuProjet>({
    queryKey: ["project-activity", id],
    enabled: Number.isInteger(id) && id > 0,
    initialPageParam: null,
    queryFn: ({ signal, pageParam }) => {
      const curseur = pageParam as Curseur | null;
      const query = curseur
        ? `?${new URLSearchParams({ cursor_at: curseur.cursor_at, cursor_id: String(curseur.cursor_id), after_day: curseur.after_day })}`
        : "";
      return api<{ project_activity: ActiviteDuProjet }>(`/my/projects/${id}/activity${query}`, { signal }).then((r) => r.project_activity);
    },
    getNextPageParam: (derniere) => derniere.suite ?? undefined,
  });
}
