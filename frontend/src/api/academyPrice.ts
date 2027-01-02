import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// Le « Prix » d'une session Academy (GET /my/academy/sessions/:id/pricing), d'après
// la section « Prix » de l'écran v1 `trainings#edit`. Garde de l'onglet Réglages :
// membre du projet, sans grant `academio`. Les écritures passent par les portes
// existantes : PATCH /projects/:id/training (prix de base, acompte, TVA,
// intitulé), POST /participant_lists/:id/participant_categories, PATCH et
// DELETE /participant_categories/:id (ids de recording), et les packs sous
// /participant_lists/:id/training_packs (créer, corriger, supprimer, sélections),
// et le calcul sous /projects/:id/training/price_estimate.

export type Rate = { id: number; label: string; price_cents: number; deposit_cents: number };
export type OtherRate = Rate & { quota: number | null; deletion: string | null };

export type PackRate = { category_id: number; label: string; price_cents: number };
export type Pack = {
  id: number;
  name: string;
  price_cents: number;
  deposit_cents: number;
  economie_cents: number;
  instead_of_cents: number;
  places: number;
  composition: { category_id: number; label: string; quantity: number }[];
  sales: number;
  revenue_cents: number;
  selections: { id: number; name: string }[];
};

// Le calcul du prix (`PriceEstimate#as_json`) : les entrées, puis les résultats du serveur.
export type CostRow = { id?: string; kind: string; label: string; per: "session" | "participant"; quantity: string; unit_cents: number };
export type Estimation = {
  lines: CostRow[];
  participants: number | null;
  margin_percent: number;
  practiced_price_incl_vat_cents?: number;
  source: "session" | "type" | "idea" | "blank";
  vat_rate: number;
  price_incl_vat_cents: number | null;
};
export type Calculation = {
  estimation: Estimation;
  // Nul sur l'écran du type (la v1 n'y met pas de bandeau) ; la phrase de la session ailleurs.
  source: string | null;
  distribute: boolean;
  shared_pot_rate: number | null;
  kinds: Record<string, { label: string; unit: string }>;
};

export type PricePage = {
  id: number;
  project_id: number;
  header: ApiSessionHeader;
  base: Rate | null;
  vat: number | null;
  // Paiement en plusieurs fois autorisé au formulaire d'inscription (2026-12-16).
  spread: boolean;
  default_label: string;
  other_rates: OtherRate[];
  pack_rates: PackRate[];
  packs: Pack[];
  participants: { id: number; name: string }[];
  calculation: Calculation;
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function usePrice(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "prix", id] as const,
    queryFn: ({ signal }) =>
      api<{ academy_session_price: PricePage }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/pricing`, { signal }).then((r) => r.academy_session_price),
    enabled: valid(id),
    retry: false,
  });
}

// Les champs d'un tarif tels que l'API les lit : des euros en texte, une clé
// vide efface (acompte → 0, quota → illimité).
export type RateFields = { label: string; price_euros: string; deposit_euros: string; quota: string };

export type PriceAction =
  | { gesture: "prix"; fields: { price_euros: string; deposit_euros: string; vat_rate: string; price_label: string; installments_allowed: boolean } }
  | { gesture: "ajouter"; fields: RateFields }
  | { gesture: "tarif"; id: number; fields: RateFields }
  | { gesture: "supprimer"; id: number }
  // `items` : { id du tarif (categorie_id) : quantité }, 0 retire le tarif du pack.
  | { gesture: "pack"; fields: PackFields }
  | { gesture: "pack_modifier"; id: number; fields: PackFields }
  | { gesture: "pack_supprimer"; id: number }
  | { gesture: "selection"; id: number; participant_id: number }
  | { gesture: "selection_retirer"; id: number; selection: number }
  // « Appliquer ce prix » enregistre d'abord le calcul, puis l'applique (la v1).
  | { gesture: "calcul"; fields: CalculationFields; appliquer: boolean }
  | { gesture: "calcul_repartir" };

// Ce que le formulaire du calcul envoie : des euros en texte, comme la v1.
export type CalculationFields = {
  participants: string;
  margin_percent: string;
  practiced_price_euros: string;
  // `id` : la dépense prévue du Budget garde ses détails et ses vraies dépenses.
  lines: { id?: string; kind: string; per: string; label: string; quantity: string; unit_euros: string }[];
};

export type PackFields = { name: string; price_euros: string; deposit_euros: string; items?: Record<string, number> };

function call(page: Pick<PricePage, "id" | "project_id">, g: PriceAction) {
  switch (g.gesture) {
    case "prix":
      return api(`/projects/${page.project_id}/training`, { method: "PATCH", body: g.fields });
    case "ajouter":
      return api(`/participant_lists/${page.id}/participant_categories`, { method: "POST", body: g.fields });
    case "tarif":
      return api(`/participant_categories/${g.id}`, { method: "PATCH", body: g.fields });
    case "supprimer":
      return api<{ message: string }>(`/participant_categories/${g.id}`, { method: "DELETE" });
    case "pack":
      return api(`/participant_lists/${page.id}/training_packs`, { method: "POST", body: g.fields });
    case "pack_modifier":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}`, { method: "PATCH", body: g.fields });
    case "pack_supprimer":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}`, { method: "DELETE" });
    case "selection":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}/selections`, { method: "POST", body: { participant_id: g.participant_id } });
    case "selection_retirer":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}/selections/${g.selection}`, { method: "DELETE" });
    case "calcul":
      return api(`/projects/${page.project_id}/training/price_estimate`, { method: "PATCH", body: g.fields }).then((r) =>
        g.appliquer ? api(`/projects/${page.project_id}/training/price_estimate/apply`, { method: "POST" }) : r,
      );
    case "calcul_repartir":
      return api(`/projects/${page.project_id}/training/price_estimate`, { method: "DELETE" });
  }
}

// La relecture fait partie du geste : le prix s'affiche aussi sur l'onglet
// Inscrit·es et dans les Réglages, tout l'Academy se relit.
export function usePriceAction(page: Pick<PricePage, "id" | "project_id">) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: PriceAction) => call(page, g) as Promise<unknown>,
    onSettled: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
