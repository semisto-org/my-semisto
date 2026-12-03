import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects/:id/reporting/design : le reporting d'un projet de
// design (app/models/rapport_design_du_projet.rb, chiffres de
// Financio::ProjectReport, ceux de l'écran v1). Montants HT, en centimes.

export type Repartition = { label: string | null; facturable: number; hors_forfait: number; semos: number; total: number };

export type OffreAcceptee = {
  source: "designer" | "terranova" | "manual";
  cents: number;
  version: number | string | null;
  acceptee_le: string | null; // AAAA-MM-JJ
  url: string | null; // l'offre du Designer
  heures_min: number | null;
  heures_max: number | null;
};

export type RapportDesign = {
  projet: { id: number; name: string; hub_id: number; interne: boolean; peut_ecrire: boolean; devis_saisi_cents: number | null };
  argent: {
    offre: OffreAcceptee | null;
    devis_cents: number | null;
    facture_cents: number;
    encaisse_cents: number;
    recettes_rattachees: boolean;
    nombre_recettes: number;
    contribution_cents: number;
    contribution_taux: number | null;
    prestations_cents: number;
    alerte: { niveau: "watch" | "loss"; pourcentage: number; depenses_cents: number; devis_cents: number } | null;
    depenses_cents: number;
    depenses: { id: number; nom: string | null; fournisseur: string | null; date: string | null; note: string | null; montant_cents: number }[];
    marge_base_cents: number | null;
    marge_cents: number | null; // null : ni devis ni recette rattachée
  };
  temps: {
    heures: Repartition;
    part_prevue: number | null;
    par_heure_cents: number | null;
    taux_reference_cents: number | null;
    valeur_hors_forfait_cents: number | null;
    par_personne: Repartition[];
    par_phase: Repartition[];
    par_mois: Repartition[]; // label AAAA-MM
  };
};

const cle = (id: number) => ["project-design-reporting", id] as const;

export function useRapportDesign(id: number) {
  return useQuery<RapportDesign>({
    queryKey: cle(id),
    enabled: Number.isInteger(id) && id > 0,
    queryFn: ({ signal }) =>
      api<{ project_design_reporting: RapportDesign }>(`/my/projects/${id}/reporting/design`, { signal }).then((r) => r.project_design_reporting),
  });
}

// Les deux gestes de l'écran v1, par la porte API des champs du design
// (`PATCH /projects/{id}`, garde de Projects::DesignsController) : le montant
// du devis (`design_quote_euros`, vide pour revenir à l'offre du Designer) et
// « Projet interne » (`design_kind`).
export function useChampsDuDesign(projet: { id: number; hub_id: number }) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (champs: { design_quote_euros: string } | { design_kind: "interne" | "client" }) =>
      api(`/projects/${projet.id}`, { method: "PATCH", hubId: projet.hub_id, body: champs }),
    onSuccess: () => client.invalidateQueries({ queryKey: cle(projet.id) }),
  });
}
