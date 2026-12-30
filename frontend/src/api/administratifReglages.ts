import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Option } from "./administratif";

// Les Réglages d'Administratif (A24), réservés à la lentille `administratio` :
// les structures juridiques, le référentiel des catégories, l'import CODA et
// le journal des pièces. Les écrans lisent leur vue (GET /my/administration/…)
// et écrivent par les gestes de la v1, avec les mêmes modèles.

type Cadre = Pick<AccueilAdministratif, "contexte" | "barre">;

// Le cadre suit la personne (structure et exercice retenus) sans filtrer ces
// écrans : on passe les choix pour que la barre les garde.
function chemin(base: string, params: URLSearchParams, cles: readonly string[] = []) {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year", ...cles]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `${base}${q ? `?${q}` : ""}`;
}

type Message = { message: string };

// ── Structures ───────────────────────────────────────────────────────────────

export type Structure = {
  id: number;
  name: string;
  default: boolean;
  enterprise_number: string | null;
  vat_regime: Option;
  address: string | null;
  email: string | null;
  phone: string | null;
  iban: string | null;
  website: string | null;
  terms_url: string | null;
  next_invoice_number: number;
  recommand_company_id: string | null;
  depenses: number;
  recettes: number;
  manquant: string[];
  supprimable: boolean;
};

export type VueStructures = Cadre & { structures: Structure[]; regimes: Option[]; liens: { messages_factures: string } };

export function useStructures(params: URLSearchParams, actif: boolean) {
  const url = chemin("/my/administration/structures", params);
  return useQuery<VueStructures>({
    queryKey: ["administratif", "structures", url],
    queryFn: ({ signal }) => api<{ administratif_structures: VueStructures }>(url, { signal }).then((r) => r.administratif_structures),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export type SaisieStructure = Partial<{
  name: string;
  enterprise_number: string;
  vat_regime: string;
  default: boolean;
  address: string;
  email: string;
  phone: string;
  iban: string;
  website: string;
  terms_url: string;
  next_invoice_number: string;
  recommand_company_id: string;
}>;

export const creerStructure = (s: SaisieStructure) => api<Message & { structure_id: number }>("/my/administration/structures", { method: "POST", body: s });
export const modifierStructure = (id: number, s: SaisieStructure) =>
  api<Message & { structure_id: number }>(`/my/administration/structures/${id}`, { method: "PATCH", body: s });
export const supprimerStructure = (id: number) => api<Message>(`/my/administration/structures/${id}`, { method: "DELETE" });

// ── Catégories ───────────────────────────────────────────────────────────────

export type Categorie = {
  id: number;
  label: string;
  kind: Option;
  enabled: boolean;
  system: boolean;
  depenses: number;
  recettes: number;
  premier: boolean;
  dernier: boolean;
};

export type HorsListe = { libelle: string; depenses: number; recettes: number; cote: string };

export type VueCategories = Cadre & { actives: Categorie[]; archivees: Categorie[]; hors_liste: HorsListe[]; cotes: Option[] };

export function useCategories(params: URLSearchParams, actif: boolean) {
  const url = chemin("/my/administration/categories", params);
  return useQuery<VueCategories>({
    queryKey: ["administratif", "categories", url],
    queryFn: ({ signal }) => api<{ administratif_categories: VueCategories }>(url, { signal }).then((r) => r.administratif_categories),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export const creerCategorie = (label: string, kind: string) =>
  api<Message & { categorie_id: number }>("/my/administration/categories", { method: "POST", body: { label, kind } });
export const modifierCategorie = (id: number, champs: { label?: string; kind?: string; enabled?: boolean }) =>
  api<Message>(`/my/administration/categories/${id}`, { method: "PATCH", body: champs });
export const supprimerCategorie = (id: number, remplacante: number | null) =>
  api<Message & { resultat: string }>(`/my/administration/categories/${id}${remplacante ? `?replace_with=${remplacante}` : ""}`, { method: "DELETE" });
export const deplacerCategorie = (id: number, direction: "up" | "down") =>
  api<Message & { deplace: boolean }>(`/my/administration/categories/${id}/move`, { method: "PATCH", body: { direction } });
export const rattacherLibelle = (from: string, into: number) =>
  api<Message>("/my/administration/categories/attach", { method: "POST", body: { from, into } });

// ── Import CODA ──────────────────────────────────────────────────────────────

export type Periode = { du: string | null; au: string | null };
export type Controle = { etat: "ok" | "ecart" | "inconnu"; ecart_cents: number | null; grand_livre_cents: number | null };

export type LigneImport = {
  id: number;
  quand: string;
  compte: string;
  fichier: string | null;
  periode: Periode;
  resultat: string;
  controle: Controle | null;
  par: string | null;
  defait: boolean;
};

export type FicheImport = LigneImport & {
  soldes: { ancien_le: string | null; ancien_cents: number | null; nouveau_le: string | null; nouveau_cents: number | null };
  cree: number;
  bloquants: number;
  fichier_url: string | null;
  mouvements: {
    id: number;
    date: string;
    montant_cents: number;
    contrepartie: string | null;
    memo: string | null;
    cree: boolean;
    rapproche: boolean;
    ecarte: boolean;
    url: string;
  }[];
};

export type Apercu = {
  compte: { id: number; nom: string };
  iban: string | null;
  iban_pose: boolean;
  periode: Periode;
  soldes: { ancien_cents: number | null; nouveau_cents: number | null };
  comptes: { create: number; adopt: number; skip: number; ignored: number };
  mouvements: { date: string; montant_cents: number; contrepartie: string | null; memo: string | null; action: string; libelle: string }[];
};

export type VueCoda = Cadre & { comptes: { id: number; nom: string; iban: string | null }[]; imports: LigneImport[] };

export function useCoda(params: URLSearchParams, actif: boolean) {
  const url = chemin("/my/administration/coda", params);
  return useQuery<VueCoda>({
    queryKey: ["administratif", "coda", url],
    queryFn: ({ signal }) => api<{ administratif_coda: VueCoda }>(url, { signal }).then((r) => r.administratif_coda),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useImportCoda(id: number | null) {
  return useQuery<FicheImport>({
    queryKey: ["administratif", "coda-import", id],
    queryFn: ({ signal }) => api<{ import: FicheImport }>(`/my/administration/coda/${id}`, { signal }).then((r) => r.import),
    enabled: id !== null,
  });
}

// L'extrait déposé : son texte, lu ici. UTF-8 quand il l'est, sinon Latin-1
// (les banques belges exportent encore les accents en ISO-8859-1), comme le
// serveur le lit. Rien ne sort ailleurs que vers l'API de My Semisto.
export const CODA_MAX = 2 * 1024 * 1024;

export async function texteExtrait(fichier: Blob): Promise<string> {
  const octets = new Uint8Array(
    typeof fichier.arrayBuffer === "function"
      ? await fichier.arrayBuffer()
      : await new Promise<ArrayBuffer>((ok, ko) => {
          const r = new FileReader();
          r.onload = () => ok(r.result as ArrayBuffer);
          r.onerror = () => ko(r.error);
          r.readAsArrayBuffer(fichier);
        }),
  );
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(octets);
  } catch {
    return new TextDecoder("iso-8859-1").decode(octets);
  }
}

export type Extrait = { cash_account_id: number; content: string; filename: string };

export const apercuCoda = (e: Extrait) => api<{ apercu: Apercu }>("/my/administration/coda/preview", { method: "POST", body: e }).then((r) => r.apercu);
export const importerCoda = (e: Extrait) => api<Message & { import_id: number }>("/my/administration/coda", { method: "POST", body: e });
export const defaireCoda = (id: number) => api<Message>(`/my/administration/coda/${id}`, { method: "DELETE" });

// ── Journal des pièces ───────────────────────────────────────────────────────

export type EvenementPiece = {
  id: number;
  sequence: number;
  action: string;
  libelle: string;
  quand: string;
  qui: string;
  source: string;
  piece: { type: string; type_libelle: string; reference: string | null; id: number; url: string | null };
  structure: string | null;
  changements: { champ: string; avant: string; apres: string }[];
  motif: string | null;
  documents: { nom: string; url: string | null }[];
};

export type VueJournal = Cadre & {
  filtres: { type: string | null; geste: string | null; du: string | null; au: string | null };
  options: { types: Option[]; gestes: Option[] };
  chaine: { intacte: boolean; premiere_rompue: number | null };
  total: number;
  page: { offset: number; par_page: number; precedent: number | null; suivant: number | null };
  evenements: EvenementPiece[];
};

export const FILTRES_JOURNAL = ["type", "intent", "since", "until", "offset"] as const;

export function useJournal(params: URLSearchParams, actif: boolean) {
  const url = chemin("/my/administration/journal", params, FILTRES_JOURNAL);
  return useQuery<VueJournal>({
    queryKey: ["administratif", "journal", url],
    queryFn: ({ signal }) => api<{ administratif_journal: VueJournal }>(url, { signal }).then((r) => r.administratif_journal),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}
