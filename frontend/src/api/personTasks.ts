import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/reports/assignments?person_id= : le travail ouvert (to-dos et
// cartes) assigné à une personne du hub, vu avec MES droits (la v1
// `/reports/assignments`, Reports::WorkQuery#assigned_to).

export type TravailAssigne = {
  id: number; // le recording
  kind: "todo" | "card";
  title: string | null;
  due_on: string | null;
  project: { id: number; name: string };
  assignees: { id: number; name: string; display_name: string }[];
};

export type TachesDeLaPersonne = {
  person: { id: number; name: string; display_name: string; me: boolean };
  items: TravailAssigne[];
};

// `id` null : le travail de la personne connectée (le défaut de la v1).
export function useTachesDeLaPersonne(id: number | null, hubId: number | null, actif = true) {
  return useQuery<TachesDeLaPersonne>({
    enabled: actif,
    queryKey: ["person-tasks", id, hubId],
    queryFn: ({ signal }) => api<TachesDeLaPersonne>(`/reports/assignments${id ? `?person_id=${id}` : ""}`, { signal, hubId }),
  });
}

// GET /api/v1/reports/people : les personnes qu'un rapport « par personne » peut
// viser (le sélecteur de la v1) : les humains du hub, par nom.
export type PersonneDeRapport = { id: number; display_name: string; me: boolean };

export function useReportPeople() {
  return useQuery<PersonneDeRapport[]>({
    queryKey: ["report-people"],
    queryFn: ({ signal }) => api<{ people: PersonneDeRapport[] }>("/reports/people", { signal }).then((r) => r.people),
  });
}
