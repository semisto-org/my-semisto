import { useQuery } from "@tanstack/react-query";
import type { ScheduleDelay } from "./academySession";
import { api } from "./client";

// L'accueil « Activités » de l'Academy (GET /my/academy/activities), réservé à
// la lentille `academio` (403 `insufficient_scope` sans elle). Les types suivent
// l'entrée OpenAPI de la même route. Les liens (`url`) mènent à l'écran v2 quand
// il existe, sinon à l'écran v1.

export type Tab = { cle: string; libelle: string; url: string };

export type WorkflowStep = {
  etat: "a_lancer" | "en_cours" | "termine";
  phase: string | null;
  phase_label: string | null;
  prochaine: { titre: string; echeance: string | null } | null;
  a_traiter: number;
};

export type SessionAcademy = {
  id: number;
  nom: string;
  url: string;
  type: { id: number; nom: string } | null;
  couleur: string;
  du: string | null;
  au: string | null;
  statut: string | null;
  annulee: boolean;
  lieu: string | null;
  inscrits: number;
  capacity: number | null;
  workflow: WorkflowStep | null;
};

export type ClassSession = {
  id: number;
  session_id: number;
  session: string;
  type: string | null;
  url: string;
  couleur: string;
  du: string;
  au: string;
  debut: string;
  fin: string | null;
  journee: boolean;
  session_from: string | null;
  session_to: string | null;
  lieu: string | null;
  animateurs: string[];
  inscrits: number;
  capacity: number | null;
  workflow: WorkflowStep | null;
  conflicts: string[];
};

export type Timeline = {
  debut: string;
  fin: string;
  previous: string;
  following: string;
  mois: string[];
  phases: { cle: string; libelle: string }[];
  lignes: { nom: string; url: string; couleur: string | null; class_sessions: ClassSession[] }[];
  conges: { du: string; au: string; libelle: string | null }[];
};

export type WorkflowDueDate = {
  id: number;
  titre: string;
  genre: string;
  kind_label: string;
  echeance: string | null;
  en_retard: boolean;
  statut: string;
  status_label: string | null;
  session: string;
  url: string;
};

export type AcademyHome = {
  onglets: Tab[];
  sous_onglets: Tab[];
  actions: { add_activity: string; add_type: string };
  a_venir: SessionAcademy[];
  passees: SessionAcademy[];
  cette_semaine: { total: number; echeances: WorkflowDueDate[] };
  frise: Timeline;
  overdue_due_dates: OverdueRegistration[];
};

// Une inscription dont l'échéancier a une échéance en retard (toutes sessions confondues).
export type OverdueRegistration = {
  id: number;
  nom: string;
  session: string;
  couleur: string;
  url: string;
  retard: ScheduleDelay;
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
