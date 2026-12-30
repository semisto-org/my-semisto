import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";
import { TIMEZONE } from "../lib/dates";

// Les fils relais de Semisto Experience vus par la coordination : la liste
// (GET /my/academy/experience/messages), un fil (…/messages/:id) et la réponse
// à l'inscrit à la place du formateur (POST …/messages/:id/reponses),
// réservés à la lentille `academio`. Les types suivent les entrées OpenAPI.

type Panes = { onglets: Tab[]; sous_onglets: Tab[]; volets: Tab[] };

type ThreadHeader = { id: number; inscrit: string; session: string; formateur: string | null };

export type ThreadRow = ThreadHeader & {
  extrait: string;
  a_repondre: boolean;
  messages: number;
  messages_libelle: string;
  dernier_le: string;
  url: string;
};

export type ThreadListPage = Panes & { fils: ThreadRow[] };

export type RelayMessage = {
  id: number;
  sens: "to_trainer" | "to_participant";
  de: string;
  coordination: boolean;
  objet: string | null;
  corps: string;
  pieces_jointes: string | null;
  le: string;
};

export type ThreadPage = Panes & {
  fil: ThreadHeader;
  messages: RelayMessage[];
  reponse: { possible: boolean; refus: string | null };
  liens: { fils: string };
};

const KEY = ["academy", "experience", "messages"] as const;

export function useThreadListPage(enabled = true) {
  return useQuery({
    queryKey: [...KEY],
    queryFn: () => api<{ academy_experience_messages: ThreadListPage }>("/my/academy/experience/messages").then((r) => r.academy_experience_messages),
    enabled,
  });
}

export function useThreadPage(id: number, enabled = true) {
  return useQuery({
    queryKey: [...KEY, id],
    queryFn: () => api<{ academy_experience_fil: ThreadPage }>(`/my/academy/experience/messages/${id}`).then((r) => r.academy_experience_fil),
    enabled,
  });
}

export function useAnswer(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { subject: string; body: string }) =>
      api<{ experience_message: { id: number }; annonce: string }>(`/my/academy/experience/messages/${id}/replies`, { method: "POST", body: v }),
    onSuccess: () => client.invalidateQueries({ queryKey: [...KEY] }),
  });
}

// « 8 oct. 2026 à 10:05 », à Bruxelles.
export function dateAndHour(iso: string): string {
  const d = new Date(iso);
  const day = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: TIMEZONE }).format(d);
  const hour = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: TIMEZONE }).format(d);
  return `${day} à ${hour}`;
}
