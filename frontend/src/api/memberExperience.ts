import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Semisto Experience dans l'Espace Membre (GET /api/v1/my/experience et
// /my/experience/:id, app/models/experience_space_screen.rb et
// experience_session_screen.rb). Les phrases et les montants arrivent écrits
// par le serveur, dans les clés i18n de la v1.

export type CarteExperience = {
  id: number;
  name: string;
  cancelled: string | null;
  date: string;
  place: string | null;
  registered: string | null;
  href: string;
};

export type EspaceExperience = {
  subtitle: string;
  sections: { key: "upcoming" | "past"; label: string; sessions: CarteExperience[] }[];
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

export function useEspaceExperience() {
  return useQuery<EspaceExperience>({
    queryKey: ["my-experience"],
    queryFn: ({ signal }) => api<{ experience: EspaceExperience }>("/my/experience", { signal }).then((r) => r.experience),
  });
}

const cleSession = (id: string | undefined) => ["my-experience", id] as const;

export function useSessionExperience(id: string | undefined) {
  return useQuery<SessionExperience>({
    queryKey: cleSession(id),
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ experience_session: SessionExperience }>(`/my/experience/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.experience_session),
  });
}

// « Écrire aux inscrits » : la réponse porte la session relue (historique compris).
export function useEcrireAuxInscrits(id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { subject: string; body: string }) =>
      api<{ experience_session: SessionExperience; notice: string }>(`/my/experience/${encodeURIComponent(id ?? "")}/email`, { method: "POST", body: v }),
    onSuccess: (r) => client.setQueryData(cleSession(id), r.experience_session),
  });
}

// Le fil relais avec UN inscrit (GET /my/experience/:id/messages/:relayId,
// app/models/experience_conversation_screen.rb). Aucune adresse n'y apparaît.
export type FilExperience = {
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

const cleFil = (id: string | undefined, relayId: string | undefined) => ["my-experience", id, "messages", relayId] as const;
const cheminFil = (id: string | undefined, relayId: string | undefined) =>
  `/my/experience/${encodeURIComponent(id ?? "")}/messages/${encodeURIComponent(relayId ?? "")}`;

export function useFilExperience(id: string | undefined, relayId: string | undefined) {
  return useQuery<FilExperience>({
    queryKey: cleFil(id, relayId),
    enabled: !!id && !!relayId,
    queryFn: ({ signal }) => api<{ experience_conversation: FilExperience }>(cheminFil(id, relayId), { signal }).then((r) => r.experience_conversation),
  });
}

// Écrire à cet inscrit : la réponse porte le fil relu ; la session (compteurs) est relue aussi.
export function useEcrireAuRelais(id: string | undefined, relayId: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { subject: string; body: string }) =>
      api<{ experience_conversation: FilExperience; notice: string }>(cheminFil(id, relayId), { method: "POST", body: v }),
    onSuccess: (r) => {
      client.setQueryData(cleFil(id, relayId), r.experience_conversation);
      void client.invalidateQueries({ queryKey: cleSession(id), exact: true });
    },
  });
}

// Les présences d'une session (GET/PUT /my/experience/:id/attendance,
// app/models/experience_attendance_screen.rb) : une colonne par séance, une ligne par inscrit.
export type PresencesExperience = {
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

const clePresences = (id: string | undefined) => ["my-experience", id, "attendance"] as const;
const cheminPresences = (id: string | undefined) => `/my/experience/${encodeURIComponent(id ?? "")}/attendance`;

export function usePresencesExperience(id: string | undefined) {
  return useQuery<PresencesExperience>({
    queryKey: clePresences(id),
    enabled: !!id,
    queryFn: ({ signal }) => api<{ experience_attendance: PresencesExperience }>(cheminPresences(id), { signal }).then((r) => r.experience_attendance),
  });
}

// Enregistrer : `present` liste les cases cochées (« séance-inscrit ») ; la réponse porte les présences relues.
export function useEnregistrerPresences(id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (present: string[]) =>
      api<{ experience_attendance: PresencesExperience; notice: string }>(cheminPresences(id), { method: "PUT", body: { present } }),
    onSuccess: (r) => client.setQueryData(clePresences(id), r.experience_attendance),
  });
}
