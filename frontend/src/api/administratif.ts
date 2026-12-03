import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";

// L'accueil d'Administratif (GET /my/administratif/accueil), réservé à la
// lentille `administratio` (403 `insufficient_scope` sans elle). Les types
// suivent l'entrée OpenAPI de la même route. Les liens (`url`) mènent à
// l'écran v2 quand il existe, sinon à l'écran v1, la structure et l'exercice
// avec.

export type EntreeBarre = { cle: string; libelle: string; url: string; badge?: number | null };
export type GroupeBarre = { cle: string; libelle: string; entrees: EntreeBarre[] };

export type Barre = {
  accueil: EntreeBarre;
  groupes: GroupeBarre[];
  reglages: EntreeBarre[];
};

export type ContexteAdministratif = {
  structures: { id: number; nom: string }[];
  structure: { id: number; nom: string } | null;
  // null : tous les exercices.
  exercice: number | null;
  exercices: { annee: number; cloture: boolean }[];
  admin: boolean;
};

export type Indicateur = { cents: number; ecart: number | null; serie: number[] };

export type PieceEnSuspens = {
  id: number;
  libelle: string;
  detail: string | null;
  en_traitement: boolean;
  echeance: string;
  jours_de_retard: number | null;
  montant_cents: number;
  url: string;
};

export type BlocEnSuspens = {
  titre: string;
  vide: string;
  total_cents: number;
  nombre: number;
  en_traitement: number;
  en_retard: number;
  en_retard_cents: number;
  url: string;
  autres: number;
  pieces: PieceEnSuspens[];
};

export type LigneATraiter = {
  cle: string;
  libelle: string;
  indice: string | null;
  ton: "urgent" | "a_faire" | "association";
  nombre: number;
  montant_cents: number | null;
  url: string;
};

export type Echeance = { cle: string; date: string; titre: string; detail: string | null; jours: number; url: string };

export type PieceRecente = { id: number; libelle: string | null; date: string | null; detail: string | null; montant_cents: number; url: string };

export type AccueilAdministratif = {
  contexte: ContexteAdministratif;
  barre: Barre;
  periode: {
    libelle: string;
    annee: number;
    trimestre: { cle: string; libelle: string } | null;
    actif: "exercice" | "trimestre";
  };
  indicateurs: {
    annee_comparee: number;
    recettes: Indicateur;
    depenses: Indicateur;
    resultat: { cents: number; pot_commun_cents: number; serie: number[] };
    caisse: { cents: number; au: string | null; serie: number[]; url: string };
  };
  vide: boolean;
  en_suspens: { a_payer: BlocEnSuspens; a_encaisser: BlocEnSuspens } | null;
  a_traiter: { total: number; lignes: LigneATraiter[] } | null;
  echeances: Echeance[];
  recentes: {
    recettes: { url: string; pieces: PieceRecente[] };
    depenses: { url: string; pieces: PieceRecente[] };
  } | null;
};

// Ce que l'adresse de l'écran choisit : la structure, l'exercice (« tous » ou
// une année ; absent, celui que la session retient) et le trimestre en cours.
export type ChoixAdministratif = { structure_id?: string | null; exercice?: string | null; periode?: string | null };

export function requeteAccueil(choix: ChoixAdministratif): string {
  const params = new URLSearchParams();
  for (const [cle, valeur] of Object.entries(choix)) if (valeur) params.set(cle, valeur);
  const q = params.toString();
  return `/my/administratif/accueil${q ? `?${q}` : ""}`;
}

export function useAccueilAdministratif(choix: ChoixAdministratif, actif: boolean) {
  return useQuery<AccueilAdministratif>({
    queryKey: ["administratif", "accueil", choix.structure_id ?? null, choix.exercice ?? null, choix.periode ?? null],
    queryFn: ({ signal }) => api<{ administratif_accueil: AccueilAdministratif }>(requeteAccueil(choix), { signal }).then((r) => r.administratif_accueil),
    enabled: actif,
    // Changer d'exercice garde l'écran en place pendant la lecture.
    placeholderData: keepPreviousData,
  });
}

export function euros(cents: number): string {
  return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100);
}
