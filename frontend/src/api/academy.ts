import { useQuery } from "@tanstack/react-query";
import type { ScheduleDelay } from "./academySession";
import { api } from "./client";

// L'accueil « Activités » de l'Academy (GET /my/academy/activities), réservé à
// la lentille `academio` (403 `insufficient_scope` sans elle). Les types suivent
// l'entrée OpenAPI de la même route. Les liens (`url`) mènent à l'écran v2 quand
// il existe, sinon à l'écran v1.

export type Tab = { key: string; label: string; url: string };

export type WorkflowStep = {
  state: "a_lancer" | "en_cours" | "termine";
  phase: string | null;
  phase_label: string | null;
  next_one: { title: string; due_date: string | null } | null;
  to_process: number;
};

export type SessionAcademy = {
  id: number;
  name: string;
  url: string;
  type: { id: number; name: string } | null;
  color: string;
  from: string | null;
  until: string | null;
  status: string | null;
  canceled: boolean;
  location: string | null;
  registrants: number;
  capacity: number | null;
  workflow: WorkflowStep | null;
};

export type ClassSession = {
  id: number;
  session_id: number;
  session: string;
  type: string | null;
  url: string;
  color: string;
  from: string;
  until: string;
  start: string;
  finish: string | null;
  all_day: boolean;
  session_from: string | null;
  session_to: string | null;
  location: string | null;
  facilitators: string[];
  registrants: number;
  capacity: number | null;
  workflow: WorkflowStep | null;
  conflicts: string[];
};

export type Timeline = {
  start: string;
  finish: string;
  previous: string;
  following: string;
  month: string[];
  phases: { key: string; label: string }[];
  rows: { name: string; url: string; color: string | null; class_sessions: ClassSession[] }[];
  holidays: { from: string; until: string; label: string | null }[];
};

export type WorkflowDueDate = {
  id: number;
  title: string;
  kind: string;
  kind_label: string;
  due_date: string | null;
  overdue: boolean;
  status: string;
  status_label: string | null;
  session: string;
  url: string;
};

export type AcademyHome = {
  tabs: Tab[];
  subtabs: Tab[];
  actions: { add_activity: string; add_type: string };
  upcoming: SessionAcademy[];
  past: SessionAcademy[];
  this_week: { total: number; due_dates: WorkflowDueDate[] };
  timeline: Timeline;
  overdue_due_dates: OverdueRegistration[];
};

// Une inscription dont l'échéancier a une échéance en retard (toutes sessions confondues).
export type OverdueRegistration = {
  id: number;
  name: string;
  session: string;
  color: string;
  url: string;
  delay: ScheduleDelay;
};

export function useAcademyHome(start: string | null, enabled = true) {
  return useQuery({
    queryKey: ["academy", "activites", start ?? "courant"],
    queryFn: ({ signal }) =>
      api<{ academy_activities: AcademyHome }>(`/my/academy/activities${start ? `?start=${encodeURIComponent(start)}` : ""}`, { signal }).then(
        (r) => r.academy_activities,
      ),
    // Changer de période garde la page affichée le temps de lire la suivante.
    placeholderData: (previous) => previous,
    enabled,
  });
}
