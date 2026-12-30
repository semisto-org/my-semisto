import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les congés scolaires du hub (GET /hub_settings/school_holidays), posés et
// retirés en PÉRIODES (POST, DELETE /hub_settings/school_holidays/:id), comme
// l'écran v1 des Paramètres du hub : admins du hub seulement. Les types suivent
// les entrées OpenAPI.

export type Period = { id: number; du: string; au: string; libelle: string | null; jours: number; jours_libelle: string };

export type SchoolHolidays = { a_venir: Period[]; passees: Period[]; resume: string | null; liens: { parametres: string } };

const KEY = ["conges-scolaires"] as const;

export function useSchoolHolidays(enabled = true) {
  return useQuery({
    queryKey: [...KEY],
    queryFn: () => api<{ conges_scolaires: SchoolHolidays }>("/hub_settings/school_holidays").then((r) => r.conges_scolaires),
    enabled,
  });
}

function useWriting<V, R>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    // La liste, et ce qui montre les congés (l'agenda, la frise d'Academy).
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: [...KEY] }), client.invalidateQueries({ queryKey: ["agenda"] }), client.invalidateQueries({ queryKey: ["academy"] })]),
  });
}

export const useSetPeriod = () =>
  useWriting<{ starts_on: string; ends_on: string; label: string }, { created_count: number }>((v) =>
    api("/hub_settings/school_holidays", { method: "POST", body: v }),
  );

export const useRemovePeriod = () =>
  useWriting<number, { deleted_count: number }>((id) => api(`/hub_settings/school_holidays/${id}`, { method: "DELETE" }));
