import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProjet } from "./myProjects";

// GET /api/v1/my/projects/:id/reporting : l'onglet « Reporting » d'un projet,
// en lecture (app/models/rapport_du_projet.rb, chiffres de ReportingController#show).

export type NaturePointage = "facturable" | "hors_forfait" | "benevole";

export type PointageDuProjet = {
  id: number;
  personne: string | null;
  date: string | null; // AAAA-MM-JJ
  description: string | null;
  heures: number;
  nature: NaturePointage;
};

export type ReportingDuProjet = {
  projet: {
    id: number;
    name: string;
    hub_id: number;
    kind: string;
    pole: PoleProjet | null;
    archived: boolean;
    design: boolean;
    academy: boolean;
  };
  onglets: { messages: boolean; taches: boolean; documents: boolean };
  heures: { total: number; dans_le_forfait: number; hors_forfait: number; benevoles: number };
  // HT, ventilations par projet ; null sur un projet de design (son rapport est `RapportDesign`).
  finances: { revenues_cents: number; expenses_cents: number } | null;
  academy: {
    participants: number;
    encaisse_cents: number;
    adhesions: number;
    categories: { label: string; prises: number; quota: number | null }[];
  } | null;
  pointages: PointageDuProjet[]; // du plus récent au plus ancien
  suivi_du_temps: boolean;
};

export function useReportingDuProjet(id: number) {
  return useQuery<ReportingDuProjet>({
    queryKey: ["project-reporting", id],
    enabled: Number.isInteger(id) && id > 0,
    queryFn: ({ signal }) => api<{ project_reporting: ReportingDuProjet }>(`/my/projects/${id}/reporting`, { signal }).then((r) => r.project_reporting),
  });
}
