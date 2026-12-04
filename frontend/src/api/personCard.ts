import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// La fiche d'une personne (GET /people/:id/card, app/models/person_card.rb),
// lue dans le hub où on la rencontre (X-Hub-Id) : hors de ce hub, 404.

export type FichePersonne = {
  id: number;
  name: string;
  display_name: string;
  avatar_url: string | null;
  me: boolean;
  role: string | null;
  groups: string[];
  local_time: string | null;
  away: { current: boolean; title: string; dates: string | null; message: string | null } | null;
  pingable: boolean;
};

export const personCardKey = (id: number, hubId: number) => ["person-card", hubId, id] as const;

export function useFichePersonne(id: number, hubId: number, ouverte: boolean) {
  return useQuery<FichePersonne>({
    queryKey: personCardKey(id, hubId),
    queryFn: ({ signal }) => api<{ person_card: FichePersonne }>(`/people/${id}/card`, { signal, hubId }).then((r) => r.person_card),
    enabled: ouverte && id > 0 && hubId > 0,
    staleTime: 60_000,
  });
}
