import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/projects/:id/reporting : l'onglet « Reporting » d'un projet,
// en lecture (app/models/rapport_du_projet.rb, chiffres de ReportingController#show).

export type ClockingKind = "facturable" | "hors_forfait" | "benevole";

export type ProjectClocking = {
  id: number;
  personne: string | null;
  date: string | null; // AAAA-MM-JJ
  description: string | null;
  heures: number;
  nature: ClockingKind;
};

export type ProjectReporting = {
  projet: {
    id: number;
    name: string;
    hub_id: number;
    kind: string;
    pole: PoleProject | null;
    archived: boolean;
    design: boolean;
    academy: boolean;
  };
  onglets: { messages: boolean; taches: boolean; documents: boolean };
  heures: { total: number; dans_le_forfait: number; hors_forfait: number; benevoles: number };
  // HT, ventilations par projet ; null sur un projet de design (son rapport est `DesignReport`).
  finances: { revenues_cents: number; expenses_cents: number } | null;
  academy: {
    participants: number;
    encaisse_cents: number;
    adhesions: number;
    categories: { label: string; prises: number; quota: number | null }[];
  } | null;
  pointages: ProjectClocking[]; // du plus récent au plus ancien
  suivi_du_temps: boolean;
};

export function useProjectReporting(id: number) {
  return useQuery<ProjectReporting>({
    queryKey: ["project-reporting", id],
    enabled: Number.isInteger(id) && id > 0,
    queryFn: ({ signal }) => api<{ project_reporting: ProjectReporting }>(`/my/projects/${id}/reporting`, { signal }).then((r) => r.project_reporting),
  });
}
