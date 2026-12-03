import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes } from "./administratif";

// La TVA du trimestre d'Administratif (GET /my/administratif/tva), réservée à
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
  liens: { depenses: string; recettes: string; listing: string; intervat: string; intervat_restitution: string | null; depot: string; structures: string };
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
  return `/my/administratif/tva${q ? `?${q}` : ""}`;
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
  const sorte = piece.sorte === "depense" ? "depense" : "recette";
  const filtres = Object.fromEntries(new URLSearchParams(chemin.split("?")[1] ?? ""));
  return api<{ piece: Piece; tva: Omit<Tva, "contexte" | "barre">; message: string }>(`/my/administratif/tva/pieces/${sorte}/${piece.id}`, {
    method: "PATCH",
    body: { ...filtres, champ, valeur },
  });
}

export function ajouterRegularisation(corps: { structure_id: number | null; quarter: string; grid: string; amount_cents: number; reason: string }) {
  return api<unknown>("/administratio/vat-adjustments", { method: "POST", body: corps });
}

export function retirerRegularisation(id: number) {
  return api<void>(`/administratio/vat-adjustments/${id}`, { method: "DELETE" });
}

// Un montant tapé (« 1 234,50 », « 29.5 », « 1.234,50 », « 1,234.56 ») en
// cents, lu comme le serveur le lit (`MontantSaisi.normaliser`) : la virgule et
// le point ensemble, le dernier des deux sépare les décimales et l'autre les
// milliers ; une virgule seule sépare les décimales ; plusieurs points sans
// virgule séparent les milliers. Deux décimales au plus : « 1.234 » ou
// « 12,345 » ne se lisent pas. null s'il n'en est pas un, ou s'il n'est pas positif.
export function centsDe(texte: string): number | null {
  let net = texte.replace(/[\s\u00a0\u202f€]/g, "");
  const virgule = net.lastIndexOf(",");
  const point = net.lastIndexOf(".");
  if (virgule >= 0 && point >= 0) net = virgule > point ? net.replace(/\./g, "").replace(",", ".") : net.replace(/,/g, "");
  else if (virgule >= 0) net = net.split(",").length === 2 ? net.replace(",", ".") : "";
  else if (point >= 0 && net.split(".").length > 2) net = net.replace(/\./g, "");
  if (!/^\d+(\.\d{1,2})?$/.test(net)) return null;
  const cents = Math.round(Number(net) * 100);
  return cents > 0 ? cents : null;
}
