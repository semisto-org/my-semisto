import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/activities (app/models/member_activities_screen.rb) : « Mes
// activités » de l'Espace Membre, ce que lit l'écran v1 /my/academy, pour MA
// fiche membre, tous mes hubs (aucun X-Hub-Id). Les libellés (statut, dates,
// compteurs) arrivent écrits par le serveur, dans les clés i18n de la v1.

export type CarteActivite = {
  id: number;
  name: string;
  type: string | null;
  status: { key: string; label: string; color: string };
  dates: string;
  sessions: string | null;
  documents: string | null;
  album: boolean;
  href: string;
};

export type SectionActivites = { key: "ongoing" | "upcoming" | "past"; label: string; color: string; activities: CarteActivite[] };

export type MesActivites = { trainer_space: string | null; whatsapp_url: string; sections: SectionActivites[] };

export function useMesActivites() {
  return useQuery<MesActivites>({
    queryKey: ["my-activities"],
    queryFn: ({ signal }) => api<{ member_activities: MesActivites }>("/my/activities", { signal }).then((r) => r.member_activities),
  });
}
