import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";

// L'onglet « E-mails » d'une session Academy (GET /my/academy/sessions/:id/emails,
// v1 `participant_lists/emails#index`) et un e-mail écrit aux participant·es
// (GET /my/academy/sessions/:id/messages/:messageId, v1 `messages#show`).
// Lecture, le formulaire d'écriture (GET .../messages/new, envoi par
// POST /participant_lists/:id/messages), et deux gestes : le rattrapage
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

// Le formulaire « Écrire aux participant·es » (GET /my/academy/sessions/:id/messages/new,
// v1 `messages#new`) ; `from` : un e-mail d'une autre session d'où repartir.
export type FichierProche = { id: number; name: string; size: number; size_label: string };
export type FormulaireMessage = {
  id: number;
  entete: EnteteSessionApi;
  emails_url: string;
  channel: string;
  candidates: { registration_id: number; name: string | null; email: string | null; checked: boolean }[];
  recipients_hint: string;
  modes: { value: "bcc" | "visible"; label: string; hint: string }[];
  facilitators: { name: string; email: string }[];
  subject_placeholder: string;
  body_placeholder: string;
  footer_hint: string;
  max_bytes: number;
  files_hint: string;
  documents: FichierProche[];
  reusable: { id: number; label: string }[];
  source: { id: number; subject: string; body_html: string; recipients_mode: "bcc" | "visible"; reused_from: string; files: FichierProche[] } | null;
};

export type EnvoiMessage = {
  subject: string;
  body: string;
  recipients_mode: string;
  participant_ids: number[];
  cc_facilitators: boolean;
  files: string[];
  document_ids: number[];
  source_message_id?: number;
  carried_file_ids: number[];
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

export function useFormulaireMessage(id: string | undefined, from: string | null) {
  return useQuery({
    queryKey: [...cleSession(id ?? ""), "messages", "new", from ?? ""],
    queryFn: () =>
      api<{ academy_session_message_form: FormulaireMessage }>(`/my/academy/sessions/${id}/messages/new${from ? `?from=${encodeURIComponent(from)}` : ""}`).then(
        (r) => r.academy_session_message_form,
      ),
    enabled: Boolean(id),
    // Un formulaire en cours ne se recharge pas sous les doigts ; repartir d'un
    // autre e-mail garde l'écran en place le temps du chargement.
    staleTime: Infinity,
    placeholderData: (avant) => avant,
    refetchOnWindowFocus: false,
  });
}

export function useEcrire(sessionId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: EnvoiMessage) => api<{ message: { id: number } }>(`/participant_lists/${sessionId}/messages`, { method: "POST", body: corps }),
    onSuccess: () => client.invalidateQueries({ queryKey: [...cleSession(sessionId), "emails"] }),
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
