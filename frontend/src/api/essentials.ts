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
  title: string;
  author: Person | null;
  date: string; // AAAA-MM-JJ
  excerpt: string | null;
  comments: number;
  project: ProjectBadge;
  link: ActivityLink;
};

export type HeldEvent = {
  recording_id: number;
  title: string;
  date: string;
  all_day: boolean;
  start: string | null; // HH:MM
  finish: string | null;
  location: string | null;
  project: ProjectBadge;
  people: Person[];
  attendees: boolean; // vrai : les présents réels ; faux : les personnes invitées
  link: ActivityLink;
};

export type FinishedTask = { recording_id: number; title: string; finished_on: string; by: Person | null; link: ActivityLink };

export type PersonHours = {
  person: Person;
  hours: number;
  hours_label: string;
  projects: { id: number; name: string; hours: number; hours_label: string }[];
};

export type Essentials = {
  period: number;
  periods: number[];
  from: string;
  until: string;
  empty: boolean;
  counts: { messages: number; events: number; tasks: number; hours: number; hours_label: string; people_hours: number };
  max_tasks_per_project: number;
  messages: PublishedMessage[];
  events: HeldEvent[];
  tasks: { project: ProjectBadge; tasks: FinishedTask[] }[];
  hours: PersonHours[];
};

export type HubEssentials = Essentials & {
  filters: { project_id: number | null; person_id: number | null };
  projects: ProjectBadge[];
  people: Person[];
};

export type AProjectEssentials = Essentials & Pick<ProjectActivity, "project" | "tabs">;

export function useHubEssentials(filters: { period: string; project: string; person: string }) {
  return useQuery<HubEssentials>({
    queryKey: ["hub-essentiel", filters.period, filters.project, filters.person],
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) => {
      const params = new URLSearchParams();
      if (filters.period) params.set("period", filters.period);
      if (filters.project) params.set("project_id", filters.project);
      if (filters.person) params.set("person_id", filters.person);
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
