import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { ProjectActivity, ActivityLink } from "./projectActivity";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/hub/essentials et /my/projects/:id/essentials : « L'essentiel »
// d'une période (app/models/period_essentials.rb, calcul v1
// `Reports::ActivityDigest`) : messages publiés, événements tenus, tâches
// terminées par projet, heures prestées par personne.

export type Person = { id: number; name: string };
export type ProjectBadge = { id: number; name: string; pole: PoleProject | null };

export type PublishedMessage = {
  recording_id: number;
  titre: string;
  author: Person | null;
  date: string; // AAAA-MM-JJ
  excerpt: string | null;
  commentaires: number;
  projet: ProjectBadge;
  lien: ActivityLink;
};

export type HeldEvent = {
  recording_id: number;
  titre: string;
  date: string;
  all_day: boolean;
  debut: string | null; // HH:MM
  fin: string | null;
  lieu: string | null;
  projet: ProjectBadge;
  personnes: Person[];
  presents: boolean; // vrai : les présents réels ; faux : les personnes invitées
  lien: ActivityLink;
};

export type FinishedTask = { recording_id: number; titre: string; finished_on: string; par: Person | null; lien: ActivityLink };

export type PersonHours = {
  personne: Person;
  heures: number;
  heures_label: string;
  projets: { id: number; name: string; heures: number; heures_label: string }[];
};

export type Essentials = {
  periode: number;
  periodes: number[];
  du: string;
  au: string;
  vide: boolean;
  compteurs: { messages: number; evenements: number; taches: number; heures: number; heures_label: string; people_hours: number };
  max_tasks_per_project: number;
  messages: PublishedMessage[];
  evenements: HeldEvent[];
  taches: { projet: ProjectBadge; taches: FinishedTask[] }[];
  heures: PersonHours[];
};

export type HubEssentials = Essentials & {
  filtres: { project_id: number | null; person_id: number | null };
  projets: ProjectBadge[];
  personnes: Person[];
};

export type AProjectEssentials = Essentials & Pick<ProjectActivity, "projet" | "onglets">;

export function useHubEssentials(filters: { periode: string; projet: string; personne: string }) {
  return useQuery<HubEssentials>({
    queryKey: ["hub-essentiel", filters.periode, filters.projet, filters.personne],
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) => {
      const params = new URLSearchParams();
      if (filters.periode) params.set("period", filters.periode);
      if (filters.projet) params.set("project_id", filters.projet);
      if (filters.personne) params.set("person_id", filters.personne);
      const query = params.size ? `?${params}` : "";
      return api<{ hub_essentials: HubEssentials }>(`/my/hub/essentials${query}`, { signal }).then((r) => r.hub_essentials);
    },
  });
}

export function useAProjectEssentials(id: number, period: string) {
  return useQuery<AProjectEssentials>({
    queryKey: ["project-essentiel", id, period],
    enabled: Number.isInteger(id) && id > 0,
    // Changer de période garde l'écran ; changer de projet ne montre jamais les chiffres d'un autre.
    placeholderData: (previous, previousQuery) => (previousQuery?.queryKey[1] === id ? previous : undefined),
    queryFn: ({ signal }) => {
      const query = period ? `?${new URLSearchParams({ period: period })}` : "";
      return api<{ project_essentials: AProjectEssentials }>(`/my/projects/${id}/essentials${query}`, { signal }).then((r) => r.project_essentials);
    },
  });
}
