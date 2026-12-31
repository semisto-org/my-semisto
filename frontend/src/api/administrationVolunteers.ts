import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns } from "./administration";

// Les Volontaires d'Administratif (GET /my/administration/volunteers), réservés
// à la lentille `administratio` : la liste nominative annuelle des
// défraiements (notes de frais km et forfaits), confrontée au barème légal de
// l'année, et la fiche d'une personne pour le tiroir. Un admin du hub voit
// tout le monde et enregistre ou retire un forfait ; un membre voit sa ligne.

export type Check = { cle: "tarif" | "plafond_annuel" | "cumul" | "km" | "ok"; libelle: string; ton: "alerte" | "attention" | "ok" };

export type VolunteerRow = {
  cle: string;
  nom: string;
  email: string | null;
  paiements: number;
  forfait_cents: number | null;
  km: number;
  montant_cents: number;
  controles: Check[];
};

export type VolunteeringRateScale = {
  km_voiture: string | null;
  km_voiture_du: string | null;
  km_voiture_au: string | null;
  taux_hub_cents: number;
  taux_hub_au_dessus: boolean | null;
  forfait: { jour_cents: number; an_cents: number; an_majore_cents: number; velo: string | null } | null;
  forfait_inconnu: string | null;
  km_cumul_max: number;
  cumul: string;
};

export type FlatRateForm = {
  membres: { id: number; nom: string }[];
  structures: { id: number; nom: string }[];
  structure_id: number | null;
  jour_cents: number | null;
};

export type VolunteerList = Pick<AdministrationHome, "contexte" | "barre"> & {
  annee: number;
  sous_titre: string;
  bareme: VolunteeringRateScale;
  obligations: string[];
  totaux: { personnes: number; km: number; montant_cents: number; forfait_cents: number; paiements: number };
  colonnes: Columns;
  lignes: VolunteerRow[];
  vide: string | null;
  csv: string;
  gestes: { ajouter: boolean };
  formulaire: FlatRateForm | null;
};

export type VolunteerPayment = {
  date: string;
  reference: string;
  regime: "km" | "forfait";
  jours: number | null;
  km: number | null;
  taux_cents: number | null;
  montant_cents: number;
  au_dessus: boolean;
  objet: string | null;
  categorie_speciale: boolean | null;
  forfait_id: number | null;
  retirable: boolean;
};

export type VolunteerRecord = {
  cle: string;
  nom: string;
  email: string | null;
  annee: number;
  faits: { km: number; montant_cents: number; forfait_cents: number | null; paiements: number };
  controles: Check[];
  paiements: VolunteerPayment[];
};

export const VOLUNTEER_FILTERS = ["structure_id", "fiscal_year"] as const;

function filters(params: URLSearchParams, extra: Record<string, string> = {}) {
  const p = new URLSearchParams(extra);
  for (const key of VOLUNTEER_FILTERS) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  return p.toString();
}

export function useVolunteers(params: URLSearchParams, active: boolean) {
  const q = filters(params);
  const path = `/my/administration/volunteers${q ? `?${q}` : ""}`;
  return useQuery<VolunteerList>({
    queryKey: ["administratif", "volontaires", path],
    queryFn: ({ signal }) => api<{ administratif_volontaires: VolunteerList }>(path, { signal }).then((r) => r.administratif_volontaires),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

// La personne du tiroir, dans la même structure et la même année que la liste.
export function useVolunteer(key: string | null, params: URLSearchParams) {
  const path = `/my/administration/volunteers/person?${filters(params, { key: key ?? "" })}`;
  return useQuery<VolunteerRecord>({
    queryKey: ["administratif", "volontaire", path],
    queryFn: ({ signal }) => api<{ volontaire: VolunteerRecord }>(path, { signal }).then((r) => r.volontaire),
    enabled: key !== null,
    retry: false,
  });
}

export type FlatRateInput = {
  user_id: string;
  volunteer_name: string;
  volunteer_email: string;
  structure_id: string;
  on: string;
  days: string;
  amount_euros: string;
  purpose: string;
  special_category: boolean;
};

// Le montant part tel qu'on l'a tapé : le serveur le lit (`EnteredAmount`) et
// refuse ce qui ne se lit pas, comme ce qui sort du barème.
export function createFlatRate(input: FlatRateInput) {
  return api<{ forfait: { id: number; cle: string; annee: number }; message: string }>("/my/administration/volunteers/allowances", {
    method: "POST",
    body: input,
  });
}

export function removeFlatRate(id: number) {
  return api<{ message: string }>(`/my/administration/volunteers/allowances/${id}`, { method: "DELETE" });
}
