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

// Le formulaire d'une idée (GET /my/academy/idees/nouvelle ou /idees/:id) : les
// notes sortent avec leurs fichiers joints (`notes_source_html`) quand l'éditeur
// sait les relire (`notes_editable`).
export type FicheIdee = {
  onglets: Onglet[];
  retour: string;
  categories: string[];
  tags_du_carnet: string[];
  idee: { id: number; titre: string; categorie: string; tags: string[]; notes: string; notes_editable: boolean; notes_source_html: string | null } | null;
};

export const ficheIdeeKey = (id: number | null) => ["academy", "idee", id ?? "nouvelle"] as const;

export function useFicheIdee(id: number | null, enabled = true) {
  return useQuery({
    queryKey: ficheIdeeKey(id),
    queryFn: ({ signal }) => api<{ academy_idee: FicheIdee }>(`/my/academy/idees/${id ?? "nouvelle"}`, { signal }).then((r) => r.academy_idee),
    enabled: enabled && (id === null || (Number.isInteger(id) && id > 0)),
  });
}

// Ce que POST et PATCH /academio/ideas acceptent (IdeaNote::EDITABLE_ATTRIBUTES) ;
// `notes` n'est envoyé que si l'éditeur sait les relire.
export type EcritureIdee = { title: string; category: string; tags: string[]; notes?: string; content?: string };

export function useEnregistrerIdee(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: EcritureIdee) =>
      api<{ idea: { id: number } }>(id === null ? "/academio/ideas" : `/academio/ideas/${id}`, { method: id === null ? "POST" : "PATCH", body: corps }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

// Le formulaire d'un code promo (GET /my/academy/codes-promo/nouveau ou /:id).
export type FicheCodePromo = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  retour: string;
  utilisations: number;
  activites_proposables: { id: number; nom: string }[];
  code: {
    id: number;
    code: string;
    libelle: string;
    genre: "percent" | "amount" | "price";
    pourcentage: string;
    montant_retire: string;
    prix_cible: string;
    du: string;
    au: string;
    max_utilisations: string;
    actif: boolean;
    activites: number[];
    supprimable: boolean;
  } | null;
};

export const ficheCodeKey = (id: number | null) => ["academy", "code-promo", id ?? "nouveau"] as const;

export function useFicheCodePromo(id: number | null, enabled = true) {
  return useQuery({
    queryKey: ficheCodeKey(id),
    queryFn: ({ signal }) => api<{ academy_code_promo: FicheCodePromo }>(`/my/academy/codes-promo/${id ?? "nouveau"}`, { signal }).then((r) => r.academy_code_promo),
    enabled: enabled && (id === null || (Number.isInteger(id) && id > 0)),
  });
}

// Ce que POST et PATCH /academio/promo_codes acceptent (PromoCode::EDITABLE_ATTRIBUTES) ;
// `amount_euros` porte le montant retiré (genre `amount`) ou le prix final (genre `price`).
export type EcritureCodePromo = {
  code: string;
  label: string;
  discount_kind: "percent" | "amount" | "price";
  percent_off: string;
  amount_euros: string;
  starts_on: string;
  ends_on: string;
  max_uses: string;
  active: boolean;
  activity_ids: number[];
};

export function useEnregistrerCodePromo(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: EcritureCodePromo) =>
      api<{ promo_code: { id: number } }>(id === null ? "/academio/promo_codes" : `/academio/promo_codes/${id}`, { method: id === null ? "POST" : "PATCH", body: corps }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

export function useSupprimerCodePromo(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<void>(`/academio/promo_codes/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: ficheCodeKey(id) });
      return client.invalidateQueries({ queryKey: ["academy"] });
    },
  });
}
