import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";

// L'onglet « E-mails » d'une session Academy (GET /my/academy/sessions/:id/emails,
// v1 `participant_lists/emails#index`) et un e-mail écrit aux participant·es
// (GET /my/academy/sessions/:id/messages/:messageId, v1 `messages#show`).
// Lecture, plus deux gestes qui ont déjà leur API : le rattrapage
// (POST /participants/:id/catch_up_messages) et relancer un envoi en échec
// (POST /participant_lists/:id/messages/:id/retry).

export type CelluleMatrice = { sent_at: string; label: string } | null;

export type PageEmails = {
  id: number;
  entete: EnteteSessionApi;
  can_write: boolean;
  write_url: string | null;
  messages: { id: number; subject: string; status: "sending" | "sent" | "failed"; status_label: string; meta: string; url: string }[];
  catch_ups: { registration_id: number; name: string; count: number; missed: string; send_label: string }[];
  journal: {
    kinds: { value: string; label: string }[];
    participants: { id: number; name: string }[];
    rows: { id: number; sent_at: string | null; sent_at_label: string | null; registration_id: number; name: string; url: string; kind: string; kind_label: string; seance: string | null; manual: boolean }[];
  };
  matrix: {
    kinds: { value: string; label: string; short: string }[];
    rows: { registration_id: number; name: string; url: string; cells: CelluleMatrice[] }[];
  };
  upcoming: {
    type: { name: string; url: string | null } | null;
    settings: { kind: string; label: string; enabled: boolean; off: string | null }[];
    hint: string;
    sessions: { id: number; label: string; cells: { kind: "reminder" | "balance" | "feedback"; date: string | null; label: string }[] }[];
  };
};

export type PageMessage = {
  id: number;
  entete: EnteteSessionApi;
  emails_url: string;
  can_retry: boolean;
  subject: string;
  status: "sending" | "sent" | "failed";
  status_label: string;
  by: string;
  error: string | null;
  from: string;
  mode: string;
  cc: string[];
  files: { name: string; url: string }[];
  body_html: string;
  delivered: { name: string | null; email: string; catch_up: string | null }[];
  excluded: string[];
};

const cleSession = (id: string | number) => ["academy", "session", String(id)];

export function useEmails(id: string | undefined) {
  return useQuery({
    queryKey: [...cleSession(id ?? ""), "emails"],
    queryFn: () => api<{ academy_session_emails: PageEmails }>(`/my/academy/sessions/${id}/emails`).then((r) => r.academy_session_emails),
    enabled: Boolean(id),
  });
}

// Un envoi encore en file se relit seul, comme la page v1 se rechargeait.
export function useMessage(id: string | undefined, messageId: string | undefined) {
  return useQuery({
    queryKey: [...cleSession(id ?? ""), "messages", messageId ?? ""],
    queryFn: () => api<{ academy_session_message: PageMessage }>(`/my/academy/sessions/${id}/messages/${messageId}`).then((r) => r.academy_session_message),
    enabled: Boolean(id && messageId),
    refetchInterval: (q) => (q.state.data?.status === "sending" ? 4000 : false),
  });
}

export function useCatchUp(sessionId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ registrationId, dismiss }: { registrationId: number; dismiss: boolean }) =>
      api<{ sent_count: number; dismissed?: boolean }>(`/participants/${registrationId}/catch_up_messages`, { method: "POST", body: dismiss ? { dismiss: true } : {} }),
    onSettled: () => client.invalidateQueries({ queryKey: cleSession(sessionId) }),
  });
}

export function useRetry(sessionId: number, messageId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/participant_lists/${sessionId}/messages/${messageId}/retry`, { method: "POST" }),
    onSettled: () => client.invalidateQueries({ queryKey: cleSession(sessionId) }),
  });
}
