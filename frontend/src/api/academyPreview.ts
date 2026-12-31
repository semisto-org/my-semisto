import { useQuery } from "@tanstack/react-query";
import type { Choice, Person } from "./academySettings";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// L'onglet « Aperçu » d'une session Academy (GET /my/academy/sessions/:id/overview,
// v1 `/participant_lists/:id/overview`) : ce qui partira tout seul, la note du
// coordinateur, les séances et la fiche modifiable sur place. Garde de l'outil
// Formation (membre du projet, sans grant `academio`). Les écritures passent
// par les portes des Réglages (`useSettingsAction`).

export type PreviewClassSession = {
  id: number;
  title: string;
  location: string | null;
  meeting_point: string | null;
  canceled: boolean;
  logistics: boolean;
  start: string;
  finish: string | null;
  all_day: boolean;
  url: string;
};

export type SessionRecord = {
  name: string;
  from: string | null;
  until: string | null;
  type: { id: number; name: string; color: string | null } | null;
  location: { id: number; name: string } | null;
  places: number;
  mode: string;
  mode_label: string;
  status: string;
  status_label: string;
  trainers: Person[];
};

// One line of « Ce qu'il reste à faire pour cette étape »: the server says what, how many and where; the screen writes it.
export type RemainingKind =
  | "price" | "place" | "seance" | "opening" | "confirm_session" | "confirm_registrations" | "stale_registrations"
  | "late_payments" | "refunds" | "attendance" | "program" | "task" | "closing";
export type Remaining = {
  kind: RemainingKind;
  late: boolean;
  count: number | null;
  cents: number | null;
  date: string | null;
  title: string | null;
  people: string[];
  url: string;
};

export type PreviewPage = {
  id: number;
  project_id: number;
  reading: boolean;
  header: ApiSessionHeader;
  emails_auto: { planned: { kind: string; label: string; date: string }[]; url: string };
  remaining: Remaining[];
  other_tasks: number;
  seats: { taken: number; capacity: number | null; free: number | null };
  money: { paid_cents: number; expected_cents: number };
  price: { cents: number; deposit_cents: number | null } | null;
  note: string;
  class_sessions: PreviewClassSession[];
  add_class_session: string | null;
  record_sheet: SessionRecord;
  form: { types: Person[]; locations: Person[]; statuses: Choice[]; modes: Choice[]; offerable_trainers: Person[] } | null;
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function usePreview(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "apercu", id],
    queryFn: ({ signal }) =>
      api<{ academy_session_preview: PreviewPage }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/overview`, { signal }).then((r) => r.academy_session_preview),
    enabled: valid(id),
    retry: false,
  });
}
