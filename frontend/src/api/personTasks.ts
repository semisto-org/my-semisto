import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/reports/assignments?person_id= : le travail ouvert (to-dos et
// cartes) assigné à une personne du hub, vu avec MES droits (la v1
// `/reports/assignments`, Reports::WorkQuery#assigned_to).

export type AssignedWork = {
  id: number; // le recording
  kind: "todo" | "card";
  title: string | null;
  due_on: string | null;
  project: { id: number; name: string };
  assignees: { id: number; name: string; display_name: string }[];
};

export type PersonTasks = {
  person: { id: number; name: string; display_name: string; me: boolean };
  items: AssignedWork[];
};

// `id` null : le travail de la personne connectée (le défaut de la v1).
export function usePersonTasks(id: number | null, hubId: number | null, active = true) {
  return useQuery<PersonTasks>({
    enabled: active,
    queryKey: ["person-tasks", id, hubId],
    queryFn: ({ signal }) => api<PersonTasks>(`/reports/assignments${id ? `?person_id=${id}` : ""}`, { signal, hubId }),
  });
}

// GET /api/v1/reports/people : les personnes qu'un rapport « par personne » peut
// viser (le sélecteur de la v1) : les humains du hub, par nom.
export type ReportPerson = { id: number; display_name: string; me: boolean };

export function usePeoplePostponement() {
  return useQuery<ReportPerson[]>({
    queryKey: ["report-people"],
    queryFn: ({ signal }) => api<{ people: ReportPerson[] }>("/reports/people", { signal }).then((r) => r.people),
  });
}
