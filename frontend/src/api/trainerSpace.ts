import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { SharedProgram } from "./academyProgram";
import type { DocumentActivite, OutilsFormateur } from "./memberActivities";

// L'Espace formateur (GET /api/v1/my/trainer et /my/trainer/:id,
// app/models/trainer_space_screen.rb et trainer_activity_screen.rb). Les gestes
// (dépôt, retrait, album) passent par /my/activities/:id/…, ceux de la fiche.

export type Statut = { key: string; label: string; color: string };

export type RessourceFormateur = { id: number; name: string; kind: "file" | "link"; href: string | null };

export type CarteFormateur = {
  id: number;
  name: string;
  type: string | null;
  status: Statut;
  dates: string;
  sessions: string | null;
  place: string | null;
  confirmed: string;
  href: string;
};

export type EspaceFormateur = {
  resources: { hub: string; folders: { title: string | null; items: RessourceFormateur[] }[] }[];
  several_hubs: boolean;
  sections: { key: "upcoming" | "past"; label: string; count: string; activities: CarteFormateur[] }[];
};

export type ActiviteFormateur = {
  id: number;
  name: string;
  type: string | null;
  status: Statut;
  experience_href: string | null;
  dates: string | null;
  sessions: { id: number; line: string; title: string | null; cancelled: boolean; album_url: string | null; album_input: string | null }[];
  places: string[];
  program?: SharedProgram | null;
  seats: { confirmed: string; hint: string; capacity: string | null; awaiting: string | null };
  general_documents: DocumentActivite[];
  session_documents: { session_id: number; label: string; documents: DocumentActivite[] }[];
  documents_empty: boolean;
  trainer_tools: OutilsFormateur | null;
  cannot_upload: string | null;
};

export function useEspaceFormateur(enabled = true) {
  return useQuery<EspaceFormateur>({
    queryKey: ["my-trainer"],
    enabled,
    queryFn: ({ signal }) => api<{ trainer_space: EspaceFormateur }>("/my/trainer", { signal }).then((r) => r.trainer_space),
  });
}

export const cleActiviteFormateur = (id: string | undefined) => ["my-trainer", id] as const;

export function useActiviteFormateur(id: string | undefined) {
  return useQuery<ActiviteFormateur>({
    queryKey: cleActiviteFormateur(id),
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ trainer_activity: ActiviteFormateur }>(`/my/trainer/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.trainer_activity),
  });
}
