import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// « Idées » (GET /my/academy/idees) et « Réglages › Codes promo »
// (GET /my/academy/codes-promo) de l'Academy, réservés à la lentille
// `academio` (403 `insufficient_scope` sans elle). Les types suivent les
// entrées OpenAPI des mêmes routes. Les gestes sur une idée passent par les
// routes qui existent (`DELETE /academio/ideas/{id}`, `POST …/promote`).

export type Idee = { id: number; titre: string; categorie: string | null; tags: string[]; apercu: string | null; modifier: string };

export type Idees = {
  onglets: Onglet[];
  total: number;
  filtres: { q: string; categorie: string | null; tag: string | null; categories: string[]; tags: string[] };
  mots: string[];
  actions: { nouvelle: string; activite: string };
  idees: Idee[];
};

export type CodePromo = {
  id: number;
  code: string;
  reduction: string;
  etat: "valid" | "inactive" | "upcoming" | "expired" | "exhausted";
  etat_libelle: string;
  activites: string[];
  libelle: string | null;
  validite: string | null;
  utilisations: number;
  utilisations_libelle: string;
  modifier: string;
};

export type CodesPromo = { onglets: Onglet[]; sous_onglets: Onglet[]; actions: { nouveau: string }; codes: CodePromo[] };

export function useIdees(params: URLSearchParams, enabled = true) {
  const requete = params.toString();
  return useQuery<Idees>({
    queryKey: ["academy", "idees", requete],
    queryFn: ({ signal }) => api<{ academy_idees: Idees }>(`/my/academy/idees${requete ? `?${requete}` : ""}`, { signal }).then((r) => r.academy_idees),
    // Chercher ou filtrer garde le carnet affiché le temps de lire la suite.
    placeholderData: keepPreviousData,
    enabled,
  });
}

export function useCodesPromo(enabled = true) {
  return useQuery<CodesPromo>({
    queryKey: ["academy", "codes-promo"],
    queryFn: ({ signal }) => api<{ academy_codes_promo: CodesPromo }>("/my/academy/codes-promo", { signal }).then((r) => r.academy_codes_promo),
    enabled,
  });
}

export function useSupprimerIdee() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<void>(`/academio/ideas/${id}`, { method: "DELETE" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "idees"] }),
  });
}

// L'idée devient une activité du catalogue (un type d'activité) et quitte le carnet.
export function usePromouvoirIdee() {
  return useMutation({
    mutationFn: ({ id, nom }: { id: number; nom: string }) =>
      api<{ activity_type: { id: number; name: string } }>(`/academio/ideas/${id}/promote`, { method: "POST", body: { name: nom } }),
  });
}
