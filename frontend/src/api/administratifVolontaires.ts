import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes } from "./administratif";

// Les Volontaires d'Administratif (GET /my/administration/volunteers), réservés
// à la lentille `administratio` : la liste nominative annuelle des
// défraiements (notes de frais km et forfaits), confrontée au barème légal de
// l'année, et la fiche d'une personne pour le tiroir. Un admin du hub voit
// tout le monde et enregistre ou retire un forfait ; un membre voit sa ligne.

export type Controle = { cle: "tarif" | "plafond_annuel" | "cumul" | "km" | "ok"; libelle: string; ton: "alerte" | "attention" | "ok" };

export type LigneVolontaire = {
  cle: string;
  nom: string;
  email: string | null;
  paiements: number;
  forfait_cents: number | null;
  km: number;
  montant_cents: number;
  controles: Controle[];
};

export type BaremeVolontariat = {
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

export type FormulaireForfait = {
  membres: { id: number; nom: string }[];
  structures: { id: number; nom: string }[];
  structure_id: number | null;
  jour_cents: number | null;
};

export type ListeVolontaires = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  annee: number;
  sous_titre: string;
  bareme: BaremeVolontariat;
  obligations: string[];
  totaux: { personnes: number; km: number; montant_cents: number; forfait_cents: number; paiements: number };
  colonnes: Colonnes;
  lignes: LigneVolontaire[];
  vide: string | null;
  csv: string;
  gestes: { ajouter: boolean };
  formulaire: FormulaireForfait | null;
};

export type PaiementVolontaire = {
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

export type FicheVolontaire = {
  cle: string;
  nom: string;
  email: string | null;
  annee: number;
  faits: { km: number; montant_cents: number; forfait_cents: number | null; paiements: number };
  controles: Controle[];
  paiements: PaiementVolontaire[];
};

export const FILTRES_VOLONTAIRES = ["structure_id", "fiscal_year"] as const;

function filtres(params: URLSearchParams, extra: Record<string, string> = {}) {
  const p = new URLSearchParams(extra);
  for (const cle of FILTRES_VOLONTAIRES) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  return p.toString();
}

export function useVolontaires(params: URLSearchParams, actif: boolean) {
  const q = filtres(params);
  const chemin = `/my/administration/volunteers${q ? `?${q}` : ""}`;
  return useQuery<ListeVolontaires>({
    queryKey: ["administratif", "volontaires", chemin],
    queryFn: ({ signal }) => api<{ administratif_volontaires: ListeVolontaires }>(chemin, { signal }).then((r) => r.administratif_volontaires),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

// La personne du tiroir, dans la même structure et la même année que la liste.
export function useVolontaire(cle: string | null, params: URLSearchParams) {
  const chemin = `/my/administration/volunteers/person?${filtres(params, { key: cle ?? "" })}`;
  return useQuery<FicheVolontaire>({
    queryKey: ["administratif", "volontaire", chemin],
    queryFn: ({ signal }) => api<{ volontaire: FicheVolontaire }>(chemin, { signal }).then((r) => r.volontaire),
    enabled: cle !== null,
    retry: false,
  });
}

export type SaisieForfait = {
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

// Le montant part tel qu'on l'a tapé : le serveur le lit (`MontantSaisi`) et
// refuse ce qui ne se lit pas, comme ce qui sort du barème.
export function creerForfait(saisie: SaisieForfait) {
  return api<{ forfait: { id: number; cle: string; annee: number }; message: string }>("/my/administration/volunteers/allowances", {
    method: "POST",
    body: saisie,
  });
}

export function retirerForfait(id: number) {
  return api<{ message: string }>(`/my/administration/volunteers/allowances/${id}`, { method: "DELETE" });
}
