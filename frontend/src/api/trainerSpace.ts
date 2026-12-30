import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { SharedProgram } from "./academyProgram";
import type { ActivityDocument, TrainerTools } from "./memberActivities";

// L'Espace formateur (GET /api/v1/my/trainer et /my/trainer/:id,
// app/models/trainer_space_screen.rb et trainer_activity_screen.rb). Les gestes
// (dépôt, retrait, album) passent par /my/activities/:id/…, ceux de la fiche.

export type Status = { key: string; label: string; color: string };

export type TrainerResource = { id: number; name: string; kind: "file" | "link"; href: string | null };

export type TrainerCard = {
  id: number;
  name: string;
  type: string | null;
  status: Status;
  dates: string;
  sessions: string | null;
  place: string | null;
  confirmed: string;
  href: string;
};

export type TrainerSpace = {
  resources: { hub: string; folders: { title: string | null; items: TrainerResource[] }[] }[];
  several_hubs: boolean;
  sections: { key: "upcoming" | "past"; label: string; count: string; activities: TrainerCard[] }[];
};

export type TrainerActivity = {
  id: number;
  name: string;
  type: string | null;
  status: Status;
  experience_href: string | null;
  dates: string | null;
  sessions: { id: number; line: string; title: string | null; cancelled: boolean; album_url: string | null; album_input: string | null }[];
  places: string[];
  program?: SharedProgram | null;
  seats: { confirmed: string; hint: string; capacity: string | null; awaiting: string | null };
  general_documents: ActivityDocument[];
  session_documents: { session_id: number; label: string; documents: ActivityDocument[] }[];
  documents_empty: boolean;
  trainer_tools: TrainerTools | null;
  cannot_upload: string | null;
};

export function useTrainerSpace(enabled = true) {
  return useQuery<TrainerSpace>({
    queryKey: ["my-trainer"],
    enabled,
    queryFn: ({ signal }) => api<{ trainer_space: TrainerSpace }>("/my/trainer", { signal }).then((r) => r.trainer_space),
  });
}

export const trainerActivityKey = (id: string | undefined) => ["my-trainer", id] as const;

export function useTrainerActivity(id: string | undefined) {
  return useQuery<TrainerActivity>({
    queryKey: trainerActivityKey(id),
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ trainer_activity: TrainerActivity }>(`/my/trainer/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.trainer_activity),
  });
}
