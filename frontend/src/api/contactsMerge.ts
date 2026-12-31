import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les doublons et la fusion de la lentille Contacts (C3), réservés à la
// lentille `contacto` (403 `insufficient_scope` sans elle). Les types suivent
// les entrées OpenAPI des mêmes routes. Une fiche d'un autre hub est
// introuvable (404).

export type MergeRecord = {
  id: number;
  nom: string;
  initiales: string;
  organisation: boolean;
  email: string | null;
  telephone: string | null;
  tva: string | null;
  created_on: string;
  url: string;
  // Ce que la fiche porte et que la fusion déplacera (« 2 inscriptions »).
  gate: string[];
  weight: number;
};

export type DuplicateGroup = {
  cle: string;
  type: "person" | "organisation";
  reasons: { cle: string; libelle: string }[];
  proposed_id: number;
  fiches: MergeRecord[];
};

export type Duplicates = { total: number; groupes: DuplicateGroup[] };

export type Comparison = {
  duplicate_groups: number;
  q: string;
  losing: (MergeRecord & { transfer: { inscriptions: number; labels: number; liens: number } }) | null;
  suggestions: MergeRecord[];
  candidates: MergeRecord[];
  total: number;
};

export type MergeResult = { message: string; absorbed: string[]; kept: MergeRecord };

export function useDuplicates(enabled = true) {
  return useQuery<Duplicates>({
    queryKey: ["contacts", "doublons"],
    queryFn: ({ signal }) => api<{ contacts_duplicates: Duplicates }>("/my/contacts/duplicates", { signal }).then((r) => r.contacts_duplicates),
    enabled,
  });
}

export function useComparison(contactId: string | null, q: string, enabled = true) {
  const p = new URLSearchParams();
  if (contactId) p.set("contact_id", contactId);
  if (q) p.set("q", q);
  const query = p.toString();
  return useQuery<Comparison>({
    queryKey: ["contacts", "fusion", query],
    queryFn: ({ signal }) => api<{ contacts_merge: Comparison }>(`/my/contacts/merge${query ? `?${query}` : ""}`, { signal }).then((r) => r.contacts_merge),
    placeholderData: keepPreviousData,
    enabled,
  });
}

// Définitif et tout ou rien : l'écran demande la confirmation avant l'appel.
export function useMerge() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: { garder_id: number; absorber_ids: number[] }) => api<MergeResult>("/my/contacts/merge", { method: "POST", body: body }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["contacts"] }),
  });
}
