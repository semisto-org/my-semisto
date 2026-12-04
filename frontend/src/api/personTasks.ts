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

export function useTachesDeLaPersonne(id: number, hubId: number | null) {
  return useQuery<TachesDeLaPersonne>({
    queryKey: ["person-tasks", id, hubId],
    queryFn: ({ signal }) => api<TachesDeLaPersonne>(`/reports/assignments?person_id=${id}`, { signal, hubId }),
  });
}
