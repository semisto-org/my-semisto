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

// GET /api/v1/my/activities/:id (app/models/member_activity_screen.rb) : la
// fiche d'une activité, ce que lit l'écran v1 /my/academy/:id. Une activité
// qui ne m'est pas accessible répond 404.

export type DocumentActivite = { id: number; name: string; meta: string | null; date: string | null; download_url: string | null };

export type InfosPratiques = {
  locations: { name: string; address: string | null }[];
  meals_html: string | null;
  accommodation_html: string | null;
  packing: string[];
};

type CorpsSession = { notes_html: string | null; practical: InfosPratiques | null; album_url: string | null; documents: DocumentActivite[] };

export type SessionVedette = CorpsSession & {
  state: "past" | "ongoing" | "upcoming" | "undated" | "cancelled";
  eyebrow: string;
  countdown: string | null;
  heading: string;
  dates: string | null;
  rdv: string | null;
};

export type SessionFrise = CorpsSession & {
  id: number;
  index: number;
  topic: string;
  dates: string;
  state: SessionVedette["state"];
  pill: { key: "cancelled" | "past" | "next" | "upcoming"; label: string };
};

export type FicheActivite = {
  id: number;
  trainer_space: string | null;
  name: string;
  eyebrow: string;
  album_url: string | null;
  progress: { label: string; percent: number } | null;
  registration: { state: string; label: string; amounts: string | null } | null;
  featured: SessionVedette | null;
  sessions: SessionFrise[];
  general_documents: DocumentActivite[];
  documents_empty: boolean;
  participants: { name: string; email: string | null; phone: string | null }[] | null;
  whatsapp_url: string;
  v1_href: string;
};

export function useFicheActivite(id: string | undefined) {
  return useQuery<FicheActivite>({
    queryKey: ["my-activity", id],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ member_activity: FicheActivite }>(`/my/activities/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.member_activity),
  });
}
