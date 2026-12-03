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

// ── Les tableaux : colonnes choisies par personne ────────────────────────────

export type Colonnes = {
  table: string;
  ordre: string[];
  masquees: string[];
  requises: string[];
  defaut: boolean;
  libelles: Record<string, string>;
};

// PATCH (l'ordre complet et les masquées) ou DELETE (retour au défaut).
export function enregistrerColonnes(table: string, choix: { ordre: string[]; masquees: string[] } | null) {
  return api<{ colonnes: Colonnes }>(`/my/administratif/colonnes/${table}`, {
    method: choix ? "PATCH" : "DELETE",
    body: choix ? { order: choix.ordre, hidden: choix.masquees } : undefined,
  }).then((r) => r.colonnes);
}

// ── Les dépenses (GET /my/administratif/depenses et /depenses/:id) ───────────

export type Option = { cle: string; libelle: string };

export type LigneDepense = {
  id: number;
  date: string | null;
  number: string | null;
  allocation: boolean;
  supplier: { nom: string; url: string } | null;
  especes: boolean;
  name: string | null;
  category: string | null;
  poles: { id: number; nom: string; couleur: string }[];
  project: string[];
  amount_excl_vat: number;
  vat_rate: string;
  multi_taux: boolean;
  status: { cle: string; libelle: string };
  payment_date: string | null;
  payment_type: string;
  piece: { etat: "present" | "manquant" | "interne" | "attendu"; nombre: number; url: string | null; titre?: string };
  rapprochements: number;
  total_incl_vat: number;
};

export type ListeDepenses = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  filtres: {
    status: string | null;
    q: string | null;
    quarter: string | null;
    pole_id: string | null;
    project_id: string | null;
    montant_min: number | null;
    montant_max: number | null;
    justificatif: string | null;
    sans_justificatif: number;
    actifs: boolean;
    options: { trimestres: Option[]; poles: Option[]; projets: Option[] };
  };
  onglets: { cle: string | null; libelle: string; nombre: number }[];
  colonnes: Colonnes;
  lignes: LigneDepense[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { amount_excl_vat: number; total_incl_vat: number };
  aucune: boolean;
  peppol_a_traiter: number;
  liens: { nouvelle: string; peppol: string };
};

export type FicheDepense = {
  id: number;
  numero: string | null;
  statut: { cle: string; libelle: string };
  fournisseur: { nom: string; url: string } | null;
  especes: boolean;
  libelle: string | null;
  ttc_cents: number;
  ht_cents: number;
  tva_cents: number;
  taux: string;
  lignes: { libelle: string | null; taux: string; ht_cents: number }[];
  date_facture: string | null;
  date_paiement: string | null;
  categorie: string | null;
  poles: { id: number; nom: string; couleur: string }[];
  structure: string | null;
  ventilation: { projet: string | null; montant_cents: number }[];
  justificatifs: { id: number; nom: string; url: string }[];
  justificatif_requis: boolean;
  mouvements: { id: number; date: string | null; compte: string | null; libelle: string | null; montant_cents: number; url: string }[];
  soldee: boolean;
  liens: { page: string; modifier: string; dupliquer: string };
};

// Les paramètres de l'écran, ceux de la v1, tels qu'ils sont dans l'adresse
// (sans `piece`, qui n'ouvre que le tiroir).
export const FILTRES_DEPENSES = ["structure_id", "exercice", "status", "q", "quarter", "pole_id", "project_id", "montant_min", "montant_max", "justificatif"] as const;

export function requeteDepenses(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of FILTRES_DEPENSES) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administratif/depenses${q ? `?${q}` : ""}`;
}

export function useDepenses(params: URLSearchParams, actif: boolean) {
  const chemin = requeteDepenses(params);
  return useQuery<ListeDepenses>({
    queryKey: ["administratif", "depenses", chemin],
    queryFn: ({ signal }) => api<{ administratif_depenses: ListeDepenses }>(chemin, { signal }).then((r) => r.administratif_depenses),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useDepense(id: number | null) {
  return useQuery<FicheDepense>({
    queryKey: ["administratif", "depense", id],
    queryFn: ({ signal }) => api<{ depense: FicheDepense }>(`/my/administratif/depenses/${id}`, { signal }).then((r) => r.depense),
    enabled: id !== null,
  });
}
