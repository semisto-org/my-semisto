import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes } from "./administratif";

// La TVA du trimestre d'Administratif (GET /my/administration/vat), réservée à
// la lentille `administratio`. Les montants sont en cents, au cent près de la
// v1 (`VatReturn`). Les types suivent l'entrée OpenAPI de la même route.

export type Choix = { valeur: string; libelle: string };

export type Manque = { cle: string; niveau: "bloque" | "a_verifier"; libelle: string; aide: string; champs: string[] };

export type Document = { id: number; nom: string; url: string };

type PieceCommune = {
  id: number;
  date: string | null;
  libelle: string;
  contrepartie: string | null;
  numero_tva: string | null;
  taux: { valeur: string; libelle: string; multi: boolean };
  categorie: string | null;
  statut: string;
  statut_libelle: string;
  documents: Document[];
  justificatif_requis: boolean;
  origine_interne: string | null;
  origine_interne_libelle: string | null;
  ht: number;
  tva: number;
  ttc: number;
  numero: string | null;
  manques: Manque[];
  verrouillee: boolean;
  // Les champs que la cellule laisse corriger (liste blanche, verrou d'exercice).
  champs: string[];
  url: string;
};

export type PieceDepense = PieceCommune & {
  sorte: "depense";
  zone: string;
  zone_libelle: string;
  nature: string | null;
  nature_libelle: string | null;
  autoliquidation: string | null;
  type: string;
  type_libelle: string;
  poles: { id: number; libelle: string }[];
  tva_autoliquidee: number;
};

export type PieceRecette = PieceCommune & {
  sorte: "recette" | "shop";
  rubrique: string | null;
  rubrique_libelle: string | null;
  pole: { id: number; libelle: string } | null;
};

export type Piece = PieceDepense | PieceRecette;

export type Grille = { code: string; libelle: string; montant: number; total: boolean };

export type ElementControle = {
  sorte: "depense" | "recette" | "mouvement";
  id: number;
  libelle: string;
  montant: number;
  url: string;
  date?: string | null;
  compte?: string | null;
  memo?: string | null;
};

export type Tva = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  sous_titre: string;
  filtres: {
    structures: { id: number; nom: string }[];
    structure_id: number | null;
    exercice: number | null;
    exercices: { annee: number; cloture: boolean }[];
    trimestres: { cle: string; libelle: string }[];
    trimestre: { cle: string; libelle: string; debut: string; fin: string; echeance: string };
  };
  franchise: { titre: string; aide: string } | null;
  verrou: { exercice: string; message: string } | null;
  synthese: {
    recettes_ht: number;
    recettes_ttc: number;
    depenses_ht: number;
    depenses_ttc: number;
    resultat_ht: number;
    solde: number;
    sens: "a_payer" | "a_recuperer";
    solde_libelle: string;
    verdict: { texte: string; compte: string | null } | null;
  };
  completude: {
    prete: boolean;
    message: string | null;
    controles: { cle: string; libelle: string; nombre: number; elements: ElementControle[]; autres: number }[];
  };
  grilles: {
    sorties: Grille[];
    entrees: Grille[];
    hors_champ: { libelle: string; montant: number };
    soldes: Grille[];
    note: string;
  } | null;
  ventilation: {
    lignes: { taux: string; libelle: string; depenses_ht: number; depenses_tva: number; recettes_ht: number; recettes_tva: number }[];
    total: { depenses_ht: number; depenses_tva: number; recettes_ht: number; recettes_tva: number };
    vide: string | null;
  };
  depot: {
    echeance: string;
    echeance_passee: boolean;
    regularisations: {
      lignes: { id: number; grille: string; libelle: string; montant: number; motif: string }[];
      grilles: { code: string; libelle: string }[];
      modifiables: boolean;
    };
    declaration: {
      id: number;
      filed_on: string;
      paid_on: string | null;
      balance_cents: number;
      restitution_requested: boolean;
      notes: string | null;
      due_on: string;
      en_retard: boolean;
      a_payer: boolean;
      payee: boolean;
      ecarts: { code: string; libelle: string; depose: number; calcule: number }[];
    } | null;
    intervat: { pret: boolean; manques: string[]; url: string };
  } | null;
  pieces: {
    onglet: "depenses" | "recettes" | "shop";
    a_corriger: boolean;
    colonnes: Colonnes;
    onglets: { cle: "depenses" | "recettes" | "shop"; libelle: string; nombre: number; a_corriger: number }[];
    lignes: Piece[];
    vide: string | null;
  };
  options: {
    taux_depense: Choix[];
    taux_recette: Choix[];
    zones: Choix[];
    natures: Choix[];
    autoliquidation: Choix[];
    autoliquidation_belgique: Choix[];
    types: Choix[];
    statuts_depense: Choix[];
    statuts_recette: Choix[];
    rubriques: Choix[];
    poles: { id: number; libelle: string }[];
    categories_depense: string[];
    categories_recette: string[];
    contacts: string[];
  };
  gestes: { corriger_pieces: boolean; deposer: boolean };
  // intervat : avec restitution=1 quand le dépôt inscrit l'a demandée ; intervat_restitution :
  // avant le dépôt, le même fichier qui demande la restitution d'un crédit (null sans crédit).
  liens: { depenses: string; recettes: string; listing: string; intervat: string; intervat_restitution: string | null; structures: string };
};

// L'adresse de l'écran garde les noms de la v1 (`quarter`, comme les liens de
// l'échéancier) ; l'API lit `trimestre`.
export function requeteTva(params: URLSearchParams): string {
  const p = new URLSearchParams();
  const copie: [string, string][] = [
    ["structure_id", "structure_id"],
    ["exercice", "exercice"],
    ["quarter", "trimestre"],
    ["onglet", "onglet"],
    ["a_corriger", "a_corriger"],
  ];
  for (const [de, vers] of copie) {
    const v = params.get(de);
    if (v) p.set(vers, v);
  }
  const q = p.toString();
  return `/my/administration/vat${q ? `?${q}` : ""}`;
}

export function useTva(params: URLSearchParams, actif: boolean) {
  const chemin = requeteTva(params);
  return useQuery<Tva>({
    queryKey: ["administratif", "tva", chemin],
    queryFn: ({ signal }) => api<{ tva: Tva }>(chemin, { signal }).then((r) => r.tva),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

// Un champ d'une pièce (PATCH) : la réponse rend la page recalculée.
export function corrigerPiece(chemin: string, piece: Piece, champ: string, valeur: string | string[]) {
  const sorte = piece.sorte === "depense" ? "expense" : "revenue";
  const filtres = Object.fromEntries(new URLSearchParams(chemin.split("?")[1] ?? ""));
  return api<{ piece: Piece; tva: Omit<Tva, "contexte" | "barre">; message: string }>(`/my/administration/vat/records/${sorte}/${piece.id}`, {
    method: "PATCH",
    body: { ...filtres, champ, valeur },
  });
}

export function ajouterRegularisation(corps: { structure_id: number | null; quarter: string; grid: string; amount_cents: number; reason: string }) {
  return api<unknown>("/administratio/vat-adjustments", { method: "POST", body: corps });
}

// Le dépôt du trimestre (v1 `tva#declare`, `update_declaration`, `destroy_declaration`) :
// les gestes de /administratio/vat-declarations, réservés aux admins du hub.
export function inscrireDepot(corps: { structure_id: number | null; quarter: string; filed_on: string; notes: string; restitution: boolean }) {
  return api<unknown>("/administratio/vat-declarations", { method: "POST", body: corps });
}

export function noterPaiementDepot(id: number, corps: { paid_on?: string; notes: string }) {
  return api<unknown>(`/administratio/vat-declarations/${id}`, { method: "PATCH", body: corps });
}

export function retirerDepot(id: number) {
  return api<void>(`/administratio/vat-declarations/${id}`, { method: "DELETE" });
}

export function retirerRegularisation(id: number) {
  return api<void>(`/administratio/vat-adjustments/${id}`, { method: "DELETE" });
}

// ── Le listing annuel des clients assujettis (v1 `tva#listing`) ──────────────

export type ClientListing = { vat_number: string; name: string; contact_id: number | null; turnover_cents: number; vat_cents: number; revenue_ids: number[] };

export type ListingClients = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  year: number;
  years: number[];
  structure: { id: number; nom: string } | null;
  structure_id: number | null;
  due_on: string;
  nihil: boolean;
  turnover_sum_cents: number;
  vat_sum_cents: number;
  clients: ClientListing[];
  below_threshold: ClientListing[];
  missing: { label: string; contact_id: number | null; turnover_cents: number; revenue_ids: number[] }[];
  ready: boolean;
  blockers: string[];
  // Pourquoi le fichier n'est pas prêt, en français ; « néant » n'est pas une panne.
  blocages: string[];
  // Le fichier XML pour Intervat (un fichier rendu par l'API), seulement s'il est prêt.
  fichier?: string;
};

// L'adresse de l'écran dit `structure_id` et `annee` ; l'API lit les mêmes noms.
export function useListingTva(params: URLSearchParams, actif: boolean) {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "annee"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return useQuery<ListingClients>({
    queryKey: ["administratif", "tva-listing", q],
    queryFn: ({ signal }) => api<{ tva_listing: ListingClients }>(`/my/administration/vat/listing${q ? `?${q}` : ""}`, { signal }).then((r) => r.tva_listing),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}
