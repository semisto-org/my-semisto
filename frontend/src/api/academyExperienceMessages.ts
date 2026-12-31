import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";
import { TIMEZONE } from "../lib/dates";

// Les fils relais de Semisto Experience vus par la coordination : la liste
// (GET /my/academy/experience/messages), un fil (…/messages/:id) et la réponse
// à l'inscrit à la place du formateur (POST …/messages/:id/reponses),
// réservés à la lentille `academio`. Les types suivent les entrées OpenAPI.

type Panes = { tabs: Tab[]; subtabs: Tab[]; panes: Tab[] };

type ThreadHeader = { id: number; registrant: string; session: string; trainer: string | null };

export type ThreadRow = ThreadHeader & {
  excerpt: string;
  to_answer: boolean;
  messages: number;
  messages_label: string;
  last_on: string;
  url: string;
};

export type ThreadListPage = Panes & { threads: ThreadRow[] };

export type RelayMessage = {
  id: number;
  direction: "to_trainer" | "to_participant";
  de: string;
  coordination: boolean;
  subject: string | null;
  body: string;
  attachments: string | null;
  le: string;
};

export type ThreadPage = Panes & {
  thread: ThreadHeader;
  messages: RelayMessage[];
  reply: { possible: boolean; refusal: string | null };
  links: { threads: string };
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
    queryFn: () => api<{ academy_experience_thread: ThreadPage }>(`/my/academy/experience/messages/${id}`).then((r) => r.academy_experience_thread),
    enabled,
  });
}

export function useAnswer(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { subject: string; body: string }) =>
      api<{ experience_message: { id: number }; announcement: string }>(`/my/academy/experience/messages/${id}/replies`, { method: "POST", body: v }),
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
