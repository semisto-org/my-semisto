import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects/:id/reporting/design : le reporting d'un projet de
// design (app/models/project_design_report.rb, chiffres de
// Financio::ProjectReport, ceux de l'écran v1). Montants HT, en centimes.

export type Breakdown = { label: string | null; facturable: number; hors_forfait: number; semos: number; total: number };

export type AcceptedOffer = {
  source: "designer" | "terranova" | "manual";
  cents: number;
  version: number | string | null;
  accepted_on: string | null; // AAAA-MM-JJ
  url: string | null; // l'offre du Designer
  min_hours: number | null;
  max_hours: number | null;
};

export type DesignReport = {
  projet: { id: number; name: string; hub_id: number; interne: boolean; can_write: boolean; entered_quote_cents: number | null };
  argent: {
    offre: AcceptedOffer | null;
    quote_cents: number | null;
    invoice_cents: number;
    collected_cents: number;
    attached_revenues: boolean;
    revenues_count: number;
    contribution_cents: number;
    contribution_rate: number | null;
    prestations_cents: number;
    alerte: { niveau: "watch" | "loss"; pourcentage: number; expenses_cents: number; quote_cents: number } | null;
    expenses_cents: number;
    depenses: { id: number; nom: string | null; fournisseur: string | null; date: string | null; note: string | null; amount_cents: number }[];
    base_margin_cents: number | null;
    margin_cents: number | null; // null : ni devis ni recette rattachée
  };
  temps: {
    heures: Breakdown;
    planned_share: number | null;
    per_hour_cents: number | null;
    reference_rate_cents: number | null;
    beyond_package_value_cents: number | null;
    by_person: Breakdown[];
    by_phase: Breakdown[];
    by_month: Breakdown[]; // label AAAA-MM
  };
};

const key = (id: number) => ["project-design-reporting", id] as const;

export function useDesignReport(id: number) {
  return useQuery<DesignReport>({
    queryKey: key(id),
    enabled: Number.isInteger(id) && id > 0,
    queryFn: ({ signal }) =>
      api<{ project_design_reporting: DesignReport }>(`/my/projects/${id}/reporting/design`, { signal }).then((r) => r.project_design_reporting),
  });
}

// Les deux gestes de l'écran v1, par la porte API des champs du design
// (`PATCH /projects/{id}`, garde de Projects::DesignsController) : le montant
// du devis (`design_quote_euros`, vide pour revenir à l'offre du Designer) et
// « Projet interne » (`design_kind`).
export function useDesignFields(project: { id: number; hub_id: number }) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (fields: { design_quote_euros: string } | { design_kind: "interne" | "client" }) =>
      api(`/projects/${project.id}`, { method: "PATCH", hubId: project.hub_id, body: fields }),
    onSuccess: () => client.invalidateQueries({ queryKey: key(project.id) }),
  });
}
