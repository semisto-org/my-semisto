import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/agenda, tous hubs fusionnés (app/models/agenda_personnel.rb).

export type Evenement = {
  id: number;
  title: string;
  starts_at: string;
  ends_at: string | null;
  all_day: boolean;
  location: string | null;
  cancelled: boolean;
  project: string;
  project_id: number;
  archived: boolean;
  hub_id: number;
  pole: string;
  organizers: string[];
  participants: number;
  mine: boolean;
  organizes: boolean;
  openable: boolean;
  website_url: string | null;
};

export type PoleLegende = { key: string; label: string; color: string };
export type Conge = { hub_id: number; du: string; au: string; label: string | null };
export type Anniversaire = { date: string; name: string };

export type Agenda = {
  debut: string;
  fin: string;
  scope: "tout" | "moi";
  date: string;
  hubs: { id: number; name: string }[];
  poles: PoleLegende[];
  evenements: Evenement[];
  conges: Conge[];
  anniversaires: Anniversaire[];
};

export function useAgenda(debut: string, fin: string, scope: "tout" | "moi") {
  return useQuery<Agenda>({
    queryKey: ["agenda", debut, fin, scope],
    queryFn: ({ signal }) =>
      api<{ agenda: Agenda }>(`/agenda?debut=${debut}&fin=${fin}&scope=${scope}`, { signal }).then((r) => r.agenda),
    // En changeant de semaine, l'ancienne reste affichée le temps que la suivante arrive.
    placeholderData: (precedent: Agenda | undefined) => precedent,
  });
}
