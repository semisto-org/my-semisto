import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Calcul, ChampsCalcul } from "./academyPrix";

// Le modèle de coûts d'un type d'activité (GET /my/academy/types/:id/couts), le
// calculateur de l'écran v1 `/academio/types/:id/edit`. Même forme que le calcul
// du prix d'une session, pour réutiliser le même calculateur. Garde : le grant
// `academio`. Il s'écrit par PATCH /academio/types/:id/cost_model (tout le modèle
// est remplacé par ce qu'on envoie).

export type CoutsDuType = {
  type: { id: number; nom: string; couleur: string; url: string };
  calcul: Calcul;
  liens: { catalogue: string; fiche: string; activite: string };
};

export const cleCouts = (id: number) => ["academy", "types", id, "couts"] as const;

export function useCoutsType(id: number, enabled = true) {
  return useQuery({
    queryKey: cleCouts(id),
    queryFn: ({ signal }) => api<{ academy_type_couts: CoutsDuType }>(`/my/academy/types/${id}/couts`, { signal }).then((r) => r.academy_type_couts),
    enabled,
  });
}

export function useEnregistrerCouts(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (champs: ChampsCalcul) => api(`/academio/types/${id}/cost_model`, { method: "PATCH", body: champs }),
    // Le modèle se lit aussi sur la fiche et la page du type : tout l'Academy se relit.
    onSettled: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
