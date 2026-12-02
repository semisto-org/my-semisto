import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les congés scolaires du hub (GET /hub_settings/school_holidays), posés et
// retirés en PÉRIODES (POST, DELETE /hub_settings/school_holidays/:id), comme
// l'écran v1 des Paramètres du hub : admins du hub seulement. Les types suivent
// les entrées OpenAPI.

export type Periode = { id: number; du: string; au: string; libelle: string | null; jours: number; jours_libelle: string };

export type CongesScolaires = { a_venir: Periode[]; passees: Periode[]; resume: string | null; liens: { parametres: string } };

const CLE = ["conges-scolaires"] as const;

export function useCongesScolaires(enabled = true) {
  return useQuery({
    queryKey: [...CLE],
    queryFn: () => api<{ conges_scolaires: CongesScolaires }>("/hub_settings/school_holidays").then((r) => r.conges_scolaires),
    enabled,
  });
}

function useEcriture<V, R>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    // La liste, et ce qui montre les congés (l'agenda, la frise d'Academy).
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: [...CLE] }), client.invalidateQueries({ queryKey: ["agenda"] }), client.invalidateQueries({ queryKey: ["academy"] })]),
  });
}

export const usePoserPeriode = () =>
  useEcriture<{ starts_on: string; ends_on: string; label: string }, { created_count: number }>((v) =>
    api("/hub_settings/school_holidays", { method: "POST", body: v }),
  );

export const useRetirerPeriode = () =>
  useEcriture<number, { deleted_count: number }>((id) => api(`/hub_settings/school_holidays/${id}`, { method: "DELETE" }));
