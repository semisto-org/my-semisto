import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/projects/:id/reporting : l'onglet « Reporting » d'un projet,
// en lecture (app/models/project_report.rb, chiffres de ReportingController#show).

export type ClockingKind = "facturable" | "hors_forfait" | "benevole";

export type ProjectClocking = {
  id: number;
  person: string | null;
  date: string | null; // AAAA-MM-JJ
  description: string | null;
  hours: number;
  nature: ClockingKind;
};

export type ProjectReporting = {
  project: {
    id: number;
    name: string;
    hub_id: number;
    kind: string;
    pole: PoleProject | null;
    archived: boolean;
    design: boolean;
    academy: boolean;
  };
  tabs: { messages: boolean; tasks: boolean; documents: boolean };
  hours: { total: number; in_package: number; beyond_package: number; volunteers: number };
  // HT, ventilations par projet ; null sur un projet de design (son rapport est `DesignReport`).
  finances: { revenues_cents: number; expenses_cents: number } | null;
  academy: {
    participants: number;
    collected_cents: number;
    memberships: number;
    categories: { label: string; taken: number; quota: number | null }[];
  } | null;
  clockings: ProjectClocking[]; // du plus récent au plus ancien
  time_tracking: boolean;
};

export function useProjectReporting(id: number) {
  return useQuery<ProjectReporting>({
    queryKey: ["project-reporting", id],
    enabled: Number.isInteger(id) && id > 0,
    queryFn: ({ signal }) => api<{ project_reporting: ProjectReporting }>(`/my/projects/${id}/reporting`, { signal }).then((r) => r.project_reporting),
  });
}
