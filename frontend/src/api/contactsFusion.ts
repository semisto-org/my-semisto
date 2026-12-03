import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les doublons et la fusion de la lentille Contacts (C3), réservés à la
// lentille `contacto` (403 `insufficient_scope` sans elle). Les types suivent
// les entrées OpenAPI des mêmes routes. Une fiche d'un autre hub est
// introuvable (404).

export type FicheFusion = {
  id: number;
  nom: string;
  initiales: string;
  organisation: boolean;
  email: string | null;
  telephone: string | null;
  tva: string | null;
  cree_le: string;
  url: string;
  // Ce que la fiche porte et que la fusion déplacera (« 2 inscriptions »).
  porte: string[];
  poids: number;
};

export type GroupeDoublons = {
  cle: string;
  type: "person" | "organisation";
  raisons: { cle: string; libelle: string }[];
  proposee_id: number;
  fiches: FicheFusion[];
};

export type Doublons = { total: number; groupes: GroupeDoublons[] };

export type Comparaison = {
  groupes_doublons: number;
  q: string;
  perdant: (FicheFusion & { transfert: { inscriptions: number; etiquettes: number; liens: number } }) | null;
  suggestions: FicheFusion[];
  candidats: FicheFusion[];
  total: number;
};

export type ResultatFusion = { message: string; absorbees: string[]; gardee: FicheFusion };

export function useDoublons(enabled = true) {
  return useQuery<Doublons>({
    queryKey: ["contacts", "doublons"],
    queryFn: ({ signal }) => api<{ contacts_doublons: Doublons }>("/my/contacts/doublons", { signal }).then((r) => r.contacts_doublons),
    enabled,
  });
}

export function useComparaison(contactId: string | null, q: string, enabled = true) {
  const p = new URLSearchParams();
  if (contactId) p.set("contact_id", contactId);
  if (q) p.set("q", q);
  const requete = p.toString();
  return useQuery<Comparaison>({
    queryKey: ["contacts", "fusion", requete],
    queryFn: ({ signal }) => api<{ contacts_fusion: Comparaison }>(`/my/contacts/fusion${requete ? `?${requete}` : ""}`, { signal }).then((r) => r.contacts_fusion),
    placeholderData: keepPreviousData,
    enabled,
  });
}

// Définitif et tout ou rien : l'écran demande la confirmation avant l'appel.
export function useFusionner() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: { garder_id: number; absorber_ids: number[] }) => api<ResultatFusion>("/my/contacts/fusion", { method: "POST", body: corps }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["contacts"] }),
  });
}
