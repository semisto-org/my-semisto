import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";

// « Idées » (GET /my/academy/ideas) et « Réglages › Codes promo »
// (GET /my/academy/promo-codes) de l'Academy, réservés à la lentille
// `academio` (403 `insufficient_scope` sans elle). Les types suivent les
// entrées OpenAPI des mêmes routes. Les gestes sur une idée passent par les
// routes qui existent (`DELETE /academio/ideas/{id}`, `POST …/promote`).

export type Idea = { id: number; title: string; category: string | null; tags: string[]; preview: string | null; edit: string };

export type Ideas = {
  tabs: Tab[];
  total: number;
  filters: { q: string; category: string | null; tag: string | null; categories: string[]; tags: string[] };
  words: string[];
  actions: { news_item: string; activity: string };
  ideas: Idea[];
};

export type PromoCode = {
  id: number;
  code: string;
  reduction: string;
  state: "valid" | "inactive" | "upcoming" | "expired" | "exhausted";
  state_label: string;
  activities: string[];
  label: string | null;
  validite: string | null;
  uses: number;
  uses_label: string;
  edit: string;
};

export type PromoCodes = { tabs: Tab[]; subtabs: Tab[]; actions: { new_item: string }; codes: PromoCode[] };

export function useIdeas(params: URLSearchParams, enabled = true) {
  const query = params.toString();
  return useQuery<Ideas>({
    queryKey: ["academy", "idees", query],
    queryFn: ({ signal }) => api<{ academy_ideas: Ideas }>(`/my/academy/ideas${query ? `?${query}` : ""}`, { signal }).then((r) => r.academy_ideas),
    // Chercher ou filtrer garde le carnet affiché le temps de lire la suite.
    placeholderData: keepPreviousData,
    enabled,
  });
}

export function usePromoCodes(enabled = true) {
  return useQuery<PromoCodes>({
    queryKey: ["academy", "codes-promo"],
    queryFn: ({ signal }) => api<{ academy_promo_codes: PromoCodes }>("/my/academy/promo-codes", { signal }).then((r) => r.academy_promo_codes),
    enabled,
  });
}

export function useDeleteIdea() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<void>(`/academio/ideas/${id}`, { method: "DELETE" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "idees"] }),
  });
}

// L'idée devient une activité du catalogue (un type d'activité) et quitte le carnet.
export function usePromoteIdea() {
  return useMutation({
    mutationFn: ({ id, name: name }: { id: number; name: string }) =>
      api<{ activity_type: { id: number; name: string } }>(`/academio/ideas/${id}/promote`, { method: "POST", body: { name: name } }),
  });
}

// Le formulaire d'une idée (GET /my/academy/ideas/new ou /:id) : les
// notes sortent avec leurs fichiers joints (`notes_source_html`) quand l'éditeur
// sait les relire (`notes_editable`).
export type IdeaRecord = {
  tabs: Tab[];
  return_to: string;
  categories: string[];
  notebook_tags: string[];
  idea: { id: number; title: string; category: string; tags: string[]; notes: string; notes_editable: boolean; notes_source_html: string | null } | null;
};

export const ideaRecordKey = (id: number | null) => ["academy", "idee", id ?? "new"] as const;

export function useIdeaRecord(id: number | null, enabled = true) {
  return useQuery({
    queryKey: ideaRecordKey(id),
    queryFn: ({ signal }) => api<{ academy_idea: IdeaRecord }>(`/my/academy/ideas/${id ?? "new"}`, { signal }).then((r) => r.academy_idea),
    enabled: enabled && (id === null || (Number.isInteger(id) && id > 0)),
  });
}

// Ce que POST et PATCH /academio/ideas acceptent (IdeaNote::EDITABLE_ATTRIBUTES) ;
// `notes` n'est envoyé que si l'éditeur sait les relire.
export type IdeaWriting = { title: string; category: string; tags: string[]; notes?: string; content?: string };

export function useSaveIdea(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: IdeaWriting) =>
      api<{ idea: { id: number } }>(id === null ? "/academio/ideas" : `/academio/ideas/${id}`, { method: id === null ? "POST" : "PATCH", body: body }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

// Le formulaire d'un code promo (GET /my/academy/promo-codes/new ou /:id).
export type PromoCodeRecord = {
  tabs: Tab[];
  subtabs: Tab[];
  return_to: string;
  uses: number;
  offerable_activities: { id: number; name: string }[];
  code: {
    id: number;
    code: string;
    label: string;
    kind: "percent" | "amount" | "price";
    percentage: string;
    removed_amount: string;
    target_price: string;
    from: string;
    until: string;
    max_uses: string;
    active: boolean;
    activities: number[];
    deletable: boolean;
  } | null;
};

export const codeRecordKey = (id: number | null) => ["academy", "code-promo", id ?? "new"] as const;

export function usePromoCodeRecord(id: number | null, enabled = true) {
  return useQuery({
    queryKey: codeRecordKey(id),
    queryFn: ({ signal }) => api<{ academy_promo_code: PromoCodeRecord }>(`/my/academy/promo-codes/${id ?? "new"}`, { signal }).then((r) => r.academy_promo_code),
    enabled: enabled && (id === null || (Number.isInteger(id) && id > 0)),
  });
}

// Ce que POST et PATCH /academio/promo_codes acceptent (PromoCode::EDITABLE_ATTRIBUTES) ;
// `amount_euros` porte le montant retiré (genre `amount`) ou le prix final (genre `price`).
export type PromoCodeWriting = {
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

export function useSavePromoCode(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: PromoCodeWriting) =>
      api<{ promo_code: { id: number } }>(id === null ? "/academio/promo_codes" : `/academio/promo_codes/${id}`, { method: id === null ? "POST" : "PATCH", body: body }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

export function useDeletePromoCode(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<void>(`/academio/promo_codes/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: codeRecordKey(id) });
      return client.invalidateQueries({ queryKey: ["academy"] });
    },
  });
}
