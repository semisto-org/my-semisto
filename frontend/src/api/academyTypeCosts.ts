import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Calculation, CalculationFields } from "./academyPrice";

// Le modèle de coûts d'un type d'activité (GET /my/academy/types/:id/costs), le
// calculateur de l'écran v1 `/academio/types/:id/edit`. Même forme que le calcul
// du prix d'une session, pour réutiliser le même calculateur. Garde : le grant
// `academio`. Il s'écrit par PATCH /academio/types/:id/cost_model (tout le modèle
// est remplacé par ce qu'on envoie).

export type TypeCosts = {
  type: { id: number; name: string; color: string; url: string };
  calculation: Calculation;
  links: { catalogue: string; record_sheet: string; activity: string };
};

export const costKey = (id: number) => ["academy", "types", id, "couts"] as const;

export function useCostsType(id: number, enabled = true) {
  return useQuery({
    queryKey: costKey(id),
    queryFn: ({ signal }) => api<{ academy_type_costs: TypeCosts }>(`/my/academy/types/${id}/costs`, { signal }).then((r) => r.academy_type_costs),
    enabled,
  });
}

export function useSaveCosts(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (fields: CalculationFields) => api(`/academio/types/${id}/cost_model`, { method: "PATCH", body: fields }),
    // Le modèle se lit aussi sur la fiche et la page du type : tout l'Academy se relit.
    onSettled: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
