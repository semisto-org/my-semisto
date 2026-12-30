import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Semisto Experience dans l'Espace Membre (GET /api/v1/my/experience et
// /my/experience/:id, app/models/experience_space_screen.rb et
// experience_session_screen.rb). Les phrases et les montants arrivent écrits
// par le serveur, dans les clés i18n de la v1.

export type ExperienceCard = {
  id: number;
  name: string;
  cancelled: string | null;
  date: string;
  place: string | null;
  registered: string | null;
  href: string;
};

export type ExperienceSpace = {
  subtitle: string;
  sections: { key: "upcoming" | "past"; label: string; sessions: ExperienceCard[] }[];
  pending_label: string;
  pending: { id: number; title: string; date: string; status: string }[];
  empty: string | null;
  propose: { label: string; href: string }[];
};

export type SessionExperience = {
  id: number;
  name: string;
  subtitle: string;
  cancelled_notice: string | null;
  registrants: {
    title: string;
    gauge: string;
    below_min: string | null;
    people: { relay_id: number; name: string; messages: string | null; replied: string | null; write: string; href: string }[];
    none: string;
    privacy: string;
  };
  after: { title: string; body: string; links: { key: string; label: string; href: string }[] };
  documents: { title: string; body: string; label: string; href: string };
  profitability: {
    title: string;
    hint: string;
    headers: { revenue: string; costs: string; share: string };
    rows: { key: "now" | "min" | "max"; label: string; revenue: string; costs: string; share: string }[];
    note: string;
  } | null;
  statement: {
    title: string;
    status: string;
    no_rule: string | null;
    figures: { key: string; label: string; amount: string }[] | null;
    footnote?: string | null;
    invoice?: { key: "invoice" | "volunteer"; title: string; lines: string[]; hint: string | null };
  } | null;
  feedbacks: { title: string; summary: string; max: number; items: { id: number; rating: number; comment: string | null }[]; privacy: string } | null;
  email: {
    title: string;
    hint: string;
    subject_label: string;
    body_label: string;
    send_label: string;
    confirm: string;
    can_send: boolean;
    history_title: string;
    history: { id: number; subject: string; meta: string; body: string }[];
  };
};

export function useExperienceSpace() {
  return useQuery<ExperienceSpace>({
    queryKey: ["my-experience"],
    queryFn: ({ signal }) => api<{ experience: ExperienceSpace }>("/my/experience", { signal }).then((r) => r.experience),
  });
}

const sessionKey = (id: string | undefined) => ["my-experience", id] as const;

export function useSessionExperience(id: string | undefined) {
  return useQuery<SessionExperience>({
    queryKey: sessionKey(id),
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ experience_session: SessionExperience }>(`/my/experience/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.experience_session),
  });
}

// « Écrire aux inscrits » : la réponse porte la session relue (historique compris).
export function useWriteToRegistrants(id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { subject: string; body: string }) =>
      api<{ experience_session: SessionExperience; notice: string }>(`/my/experience/${encodeURIComponent(id ?? "")}/email`, { method: "POST", body: v }),
    onSuccess: (r) => client.setQueryData(sessionKey(id), r.experience_session),
  });
}

// Le fil relais avec UN inscrit (GET /my/experience/:id/messages/:relayId,
// app/models/experience_conversation_screen.rb). Aucune adresse n'y apparaît.
export type ExperienceThread = {
  id: number;
  activity_id: number;
  title: string;
  subtitle: string;
  back: { label: string; href: string };
  empty: string;
  messages: {
    id: number;
    direction: "to_participant" | "to_trainer";
    author: string;
    date: string;
    subject: string | null;
    body: string;
    attachments: string | null;
  }[];
  form: { title: string; hint: string; subject_label: string; body_label: string; send_label: string; no_email: string | null };
};

const threadKey = (id: string | undefined, relayId: string | undefined) => ["my-experience", id, "messages", relayId] as const;
const threadPath = (id: string | undefined, relayId: string | undefined) =>
  `/my/experience/${encodeURIComponent(id ?? "")}/messages/${encodeURIComponent(relayId ?? "")}`;

export function useExperienceThread(id: string | undefined, relayId: string | undefined) {
  return useQuery<ExperienceThread>({
    queryKey: threadKey(id, relayId),
    enabled: !!id && !!relayId,
    queryFn: ({ signal }) => api<{ experience_conversation: ExperienceThread }>(threadPath(id, relayId), { signal }).then((r) => r.experience_conversation),
  });
}

// Écrire à cet inscrit : la réponse porte le fil relu ; la session (compteurs) est relue aussi.
export function useWriteToRelay(id: string | undefined, relayId: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { subject: string; body: string }) =>
      api<{ experience_conversation: ExperienceThread; notice: string }>(threadPath(id, relayId), { method: "POST", body: v }),
    onSuccess: (r) => {
      client.setQueryData(threadKey(id, relayId), r.experience_conversation);
      void client.invalidateQueries({ queryKey: sessionKey(id), exact: true });
    },
  });
}

// Les présences d'une session (GET/PUT /my/experience/:id/attendance,
// app/models/experience_attendance_screen.rb) : une colonne par séance, une ligne par inscrit.
export type ExperienceAttendanceData = {
  activity_id: number;
  title: string;
  subtitle: string;
  back: { label: string; href: string };
  empty: string | null;
  not_yet: string | null;
  people_label: string;
  entries: { id: number; label: string; long_label: string | null; open: boolean }[];
  participants: { id: number; name: string; present: number[] }[];
  count: string | null;
  save_label: string;
};

const attendanceKey = (id: string | undefined) => ["my-experience", id, "attendance"] as const;
const attendancePath = (id: string | undefined) => `/my/experience/${encodeURIComponent(id ?? "")}/attendance`;

export function useExperienceAttendances(id: string | undefined) {
  return useQuery<ExperienceAttendanceData>({
    queryKey: attendanceKey(id),
    enabled: !!id,
    queryFn: ({ signal }) => api<{ experience_attendance: ExperienceAttendanceData }>(attendancePath(id), { signal }).then((r) => r.experience_attendance),
  });
}

// Enregistrer : `present` liste les cases cochées (« séance-inscrit ») ; la réponse porte les présences relues.
export function useSaveAttendances(id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (present: string[]) =>
      api<{ experience_attendance: ExperienceAttendanceData; notice: string }>(attendancePath(id), { method: "PUT", body: { present } }),
    onSuccess: (r) => client.setQueryData(attendanceKey(id), r.experience_attendance),
  });
}

// Les frais du formateur pour une session (GET/POST /my/experience/:id/expenses,
// DELETE …/expenses/:expenseId ; app/models/experience_expenses_screen.rb).
export type ExperienceExpenses = {
  activity_id: number;
  title: string;
  subtitle: string;
  back: { label: string; href: string };
  mine_title: string;
  total: string;
  none: string;
  items: { id: number; name: string; unplanned: string | null; meta: string; amount: string; can_destroy: boolean }[];
  destroy_label: string;
  destroy_confirm: string;
  planned_title: string;
  planned: string[];
  cap_hint: string;
  form: {
    title: string;
    planned_label: string;
    choose: string;
    options: { value: string; label: string }[];
    name_label: string;
    name_placeholder: string;
    supplier_label: string;
    date_label: string;
    date_default: string;
    amount_label: string;
    document_label: string;
    unplanned_hint: string;
    submit_label: string;
  };
};

export type NewFees = { planned_cost: string; name: string; supplier: string; invoice_date: string; amount: string; document: string };

const feesKey = (id: string | undefined) => ["my-experience", id, "expenses"] as const;
const feesPath = (id: string | undefined) => `/my/experience/${encodeURIComponent(id ?? "")}/expenses`;

export function useExperienceFees(id: string | undefined) {
  return useQuery<ExperienceExpenses>({
    queryKey: feesKey(id),
    enabled: !!id,
    queryFn: ({ signal }) => api<{ experience_expenses: ExperienceExpenses }>(feesPath(id), { signal }).then((r) => r.experience_expenses),
  });
}

// Encoder un frais : le justificatif est déjà parti (`document` = son signed_id).
// La réponse porte les frais relus ; la session (son décompte) est relue aussi.
export function useEncodeFees(id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: NewFees) => api<{ experience_expenses: ExperienceExpenses; notice: string }>(feesPath(id), { method: "POST", body: v }),
    onSuccess: (r) => {
      client.setQueryData(feesKey(id), r.experience_expenses);
      void client.invalidateQueries({ queryKey: sessionKey(id), exact: true });
    },
  });
}

export function useRemoveFees(id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (expenseId: number) => api<{ experience_expenses: ExperienceExpenses; notice: string }>(`${feesPath(id)}/${expenseId}`, { method: "DELETE" }),
    onSuccess: (r) => {
      client.setQueryData(feesKey(id), r.experience_expenses);
      void client.invalidateQueries({ queryKey: sessionKey(id), exact: true });
    },
  });
}
