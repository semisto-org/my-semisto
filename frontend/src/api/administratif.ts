import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api, ApiError } from "./client";

// L'accueil d'Administratif (GET /my/administration/home), réservé à la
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
  for (const [name, value] of Object.entries({ structure_id: choix.structure_id, fiscal_year: choix.exercice, period: choix.periode })) if (value) params.set(name, value);
  const q = params.toString();
  return `/my/administration/home${q ? `?${q}` : ""}`;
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

// The thousands separator is a full no-break space: Intl's narrow one (U+202F)
// all but vanishes in Lato Black, so « 1 523,29 € » read « 1523,29 € » (audit design, lot 6).
export function euros(cents: number): string {
  return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR" }).format(cents / 100).replace(/\u202f/g, "\u00a0");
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
  return api<{ colonnes: Colonnes }>(`/my/administration/columns/${table}`, {
    method: choix ? "PATCH" : "DELETE",
    body: choix ? { order: choix.ordre, hidden: choix.masquees } : undefined,
  }).then((r) => r.colonnes);
}

// ── Les dépenses (GET /my/administration/expenses et /depenses/:id) ───────────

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
  // Une pièce d'un exercice clôturé : l'exercice et les champs qui y restent libres.
  cloture: ExerciceClos | null;
  status: { cle: string; libelle: string };
  payment_date: string | null;
  payment_type: string;
  piece: { etat: "present" | "manquant" | "interne" | "attendu"; nombre: number; url: string | null; titre?: string };
  rapprochements: number;
  comptes: Compte[];
  total_incl_vat: number;
  // Les valeurs brutes que les cellules éditables rouvrent.
  valeurs: {
    name: string;
    category: string;
    invoice_date: string | null;
    payment_date: string | null;
    supplier_contact_id: string | null;
    pole_ids: string[];
    project_id: string | null;
    plusieurs_projets: boolean;
    amount_excl_vat: string;
    total_incl_vat: string;
    vat_rate: string;
    status: string;
    payment_type: string;
  };
};

// Un compte de trésorerie et son logo (v1 `compte_logo`) : une clé connue
// (stripe, triodos, caisse…) ou des lettres sur un fond.
export type Compte = { id: number; nom: string; logo: string; fond: string | null; lettres: string | null };

export type EvenementJournal = {
  id: number;
  action: string;
  libelle: string;
  quand: string;
  qui: string;
  source: string;
  changements: { champ: string; avant: string; apres: string }[];
  motif: string | null;
  documents: { nom: string; url: string | null }[];
};

// Les filtres de la v1, communs aux Dépenses et aux Recettes (mêmes paramètres).
export type FiltresPieces = {
  status: string | null;
  q: string | null;
  quarter: string | null;
  pole_id: string | null;
  project_id: string | null;
  // Le projet retenu, pour le libellé du champ (la liste se cherche).
  projet: Option | null;
  montant_min: number | null;
  montant_max: number | null;
  justificatif: string | null;
  sans_justificatif: number;
  actifs: boolean;
  // projets_ventiles : le filtre « Projet ventilé » a lieu d'être.
  options: { trimestres: Option[]; poles: Option[]; projets_ventiles: boolean };
};

// Une liste de pièces (dépenses, recettes) : filtres, onglets comptés dans le
// filtre, colonnes de la personne, rangées, totaux sur tout le filtre.
export type ListePieces<L> = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  filtres: FiltresPieces;
  onglets: { cle: string | null; libelle: string; nombre: number }[];
  colonnes: Colonnes;
  lignes: L[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { amount_excl_vat: number; total_incl_vat: number };
  aucune: boolean;
};

// Ce que la colonne Pièce d'une rangée sait : le justificatif et les mouvements rapprochés.
export type JustificatifLigne = {
  piece: { etat: "present" | "manquant" | "interne" | "attendu"; nombre: number; url: string | null; titre?: string };
  rapprochements: number;
  comptes: Compte[];
};

export type ListeDepenses = ListePieces<LigneDepense> & {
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
  justificatifs: { id: number; nom: string; url: string; type?: string }[];
  justificatif_requis: boolean;
  mouvements: { id: number; date: string | null; compte: string | null; libelle: string | null; montant_cents: number; url: string }[];
  soldee: boolean;
  comptes: Compte[];
  verrouillee: boolean;
  suppression: { possible: boolean; motif_requis: boolean; refus: string | null };
  journal: EvenementJournal[];
  liens: { page: string; modifier: string; dupliquer: string };
};

// Les paramètres de l'écran, ceux de la v1, tels qu'ils sont dans l'adresse
// (sans `piece`, qui n'ouvre que le tiroir).
export const FILTRES_DEPENSES = ["structure_id", "fiscal_year", "status", "q", "quarter", "pole_id", "project_id", "amount_min", "amount_max", "receipt"] as const;

export function requeteDepenses(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of FILTRES_DEPENSES) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/expenses${q ? `?${q}` : ""}`;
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

// Le verrou d'une pièce d'un exercice clôturé (v1 : « Exercice X clôturé »).
export type ExerciceClos = { exercice: string; libres: string[] };

// ── La mémoire des filtres (GET/PUT /my/administration/filters/:liste) ───────
// Même mémoire que les listes v1 (la session, par hub et par liste).

export type ListeMemorisee = "expenses" | "revenues";

export function lireFiltresRetenus(liste: ListeMemorisee, signal?: AbortSignal) {
  return api<{ filtres?: Record<string, string> }>(`/my/administration/filters/${liste}`, { signal }).then((r) => r.filtres ?? {});
}

export function retenirFiltres(liste: ListeMemorisee, filtres: Record<string, string>) {
  return api<{ filtres?: Record<string, string> }>(`/my/administration/filters/${liste}`, { method: "PUT", body: { filtres }, keepalive: true });
}

export function useDepense(id: number | null) {
  return useQuery<FicheDepense>({
    queryKey: ["administratif", "depense", id],
    queryFn: ({ signal }) => api<{ depense: FicheDepense }>(`/my/administration/expenses/${id}`, { signal }).then((r) => r.depense),
    enabled: id !== null,
  });
}

// ── Les fournisseurs (GET /my/administration/suppliers, /:id, /by-name) ───

export type LigneFournisseur = {
  // La clé de la rangée : « c<id> » pour un contact, « n:<nom> » pour un nom tapé.
  cle: string;
  contact_id: number | null;
  name: string;
  role: Option;
  pieces: number;
  depenses: number;
  depenses_nb: number;
  recettes: number;
  recettes_nb: number;
  a_payer: number;
  derniere: string | null;
  membre: { etat: "en_ordre" | "echue"; jusquau: string | null } | null;
  semos: number | null;
  vat_number: string | null;
  email: string | null;
  city: string | null;
  page: string | null;
};

export type ListeFournisseurs = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  filtres: {
    q: string | null;
    roles: string[];
    tri: string | null;
    sens: "asc" | "desc" | null;
    actifs: boolean;
    options: { roles: Option[]; tris: Option[] };
  };
  colonnes: Colonnes;
  lignes: LigneFournisseur[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { depenses: number; recettes: number; a_payer: number };
  aucun: boolean;
};

export type FicheFournisseur = {
  contact_id: number | null;
  nom: string;
  role: Option;
  premiere_piece: string | null;
  derniere_piece: string | null;
  chiffres: {
    depenses_ttc: number;
    depenses_ht: number;
    depenses_nb: number;
    recettes_ttc: number;
    recettes_ht: number;
    recettes_nb: number;
    a_payer: number;
    a_payer_nb: number;
    a_encaisser: number;
    sans_justificatif: number;
  };
  facturation: { vat_number: string | null; email: string | null; phone: string | null; adresse: string | null } | null;
  // Les valeurs de la fiche de facturation (un contact du hub), pour « Modifier ».
  contact: ({ kind: string } & Record<ChampContact, string | null>) | null;
  // Toutes les pièces (100 de chaque sorte au plus, comme la page v1), la plus récente d'abord.
  pieces: { type: "depense" | "recette"; id: number; date: string | null; libelle: string | null; montant_cents: number; url: string }[];
  pieces_total: { depenses: number; recettes: number };
  // Par année, ou par trimestre quand un exercice est choisi (`periode` vaut alors « T1 »…).
  par_periode: {
    mode: "annee" | "trimestre";
    annee: number | null;
    lignes: FournisseurPeriode[];
    total: { depenses_ht: number; depenses_tva: number; depenses_ttc: number; recettes_ttc: number; pieces: number } | null;
  };
  // HTVA ; une dépense sur plusieurs pôles s'y partage à parts égales.
  repartition: { par_pole: FournisseurPart[]; par_categorie: FournisseurPart[] };
  mouvements: { a_rapprocher: FournisseurMouvements; rapproches: FournisseurMouvements };
  // Les années où le fournisseur a au moins une pièce, la plus récente d'abord.
  annees: number[];
  liens: { page: string | null; depenses: string; recettes: string; a_payer: string; sans_justificatif: string };
};

export type FournisseurPeriode = {
  periode: string;
  annee: number | null;
  depenses_ht: number;
  depenses_tva: number;
  depenses_ttc: number;
  depenses_nb: number;
  recettes_ttc: number;
  recettes_nb: number;
};
export type FournisseurPart = { pole_id?: number | null; couleur?: string; libelle: string; cents: number; nb: number };
export type FournisseurMouvements = {
  total: number;
  lignes: { id: number; date: string | null; contrepartie: string | null; libelle: string | null; compte: string | null; montant_cents: number; url: string }[];
};

// Les paramètres de l'écran, ceux de la v1 (`roles[]` à choix multiple), sans
// `contact` ni `nom`, qui n'ouvrent que le tiroir.
export const FILTRES_FOURNISSEURS = ["structure_id", "fiscal_year", "q", "sort", "direction"] as const;

export function requeteFournisseurs(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of FILTRES_FOURNISSEURS) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  for (const r of params.getAll("roles[]")) p.append("roles[]", r);
  const q = p.toString();
  return `/my/administration/suppliers${q ? `?${q}` : ""}`;
}

export function useFournisseurs(params: URLSearchParams, actif: boolean) {
  const chemin = requeteFournisseurs(params);
  return useQuery<ListeFournisseurs>({
    queryKey: ["administratif", "fournisseurs", chemin],
    queryFn: ({ signal }) => api<{ administratif_fournisseurs: ListeFournisseurs }>(chemin, { signal }).then((r) => r.administratif_fournisseurs),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

// La fiche de facturation d'un contact, comme la v1 (`InvoiceBuyersController::FIELDS`).
export const CHAMPS_CONTACT = ["organisation_name", "first_name", "last_name", "vat_number", "email", "street", "postal_code", "city", "country"] as const;
export type ChampContact = (typeof CHAMPS_CONTACT)[number];

export function modifierFournisseur(id: number, champs: Partial<Record<ChampContact, string>>) {
  return api<{ fournisseur: FicheFournisseur }>(`/my/administration/suppliers/${id}`, { method: "PATCH", body: { contact: champs } }).then((r) => r.fournisseur);
}

// Le tiroir : un contact (`contact`) ou un nom tapé (`nom`), sur l'exercice de l'écran.
export function useFournisseur(choix: { contact: number | null; nom: string | null }, params: URLSearchParams) {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  if (choix.contact === null && choix.nom) p.set("name", choix.nom);
  const q = p.toString();
  const chemin = `/my/administration/suppliers/${choix.contact ?? "by-name"}${q ? `?${q}` : ""}`;
  return useQuery<FicheFournisseur>({
    queryKey: ["administratif", "fournisseur", chemin],
    queryFn: ({ signal }) => api<{ fournisseur: FicheFournisseur }>(chemin, { signal }).then((r) => r.fournisseur),
    enabled: choix.contact !== null || !!choix.nom,
  });
}

// ── L'édition (cellule, formulaire du tiroir, suppression) ───────────────────

// Une écriture refusée : `fiscal_year_closed` (exercice clôturé) ou `invalid`,
// avec les messages, et pour une cellule le champ.
export type Refus = { code: string; messages: string[]; field?: string | null; champs?: Record<string, string[]> };

export function refusDe(e: unknown): Refus {
  if (e instanceof ApiError) {
    const corps = (e.details as { error?: Partial<Refus> }).error ?? {};
    return { code: e.code, messages: corps.messages ?? [], field: corps.field ?? null, champs: corps.champs ?? {} };
  }
  return { code: "reseau", messages: [] };
}

export const EXERCICE_CLOTURE = "Cet exercice est clôturé : la pièce ne se modifie plus. Passe la correction dans l'exercice ouvert.";

export function messageRefus(r: Refus, defaut = "L'enregistrement n'a pas abouti. Réessaie."): string {
  if (r.code === "fiscal_year_closed") return EXERCICE_CLOTURE;
  if (r.code === "not_found") return "Cet élément n'existe plus ou n'est pas de ce hub.";
  return r.messages.length ? r.messages.join(" ") : defaut;
}

export function enregistrerChamp(id: number, champ: string, valeur: string | string[]) {
  return api<{ ligne: LigneDepense }>(`/my/administration/expenses/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.ligne);
}

export type OptionsDepense = {
  structures: Option[];
  statuts: Option[];
  taux: Option[];
  zones: Option[];
  taux_autoliquidation: Option[];
  natures: Option[];
  types: Option[];
  paiements: Option[];
  categories: string[];
  poles: (Option & { couleur: string })[];
};

export type LigneSaisie = { id?: number | null; label: string; amount_euros: string; vat_rate: string; _destroy?: boolean };
// `projet` : le nom du projet choisi, pour le champ cherché (absent sur une ligne neuve).
export type VentilationSaisie = { id?: number | null; project_id: string; projet?: string | null; amount_euros: string; note: string; budget_line_id?: string | null; budget_line_settled?: boolean; _destroy?: boolean };

export type ValeursDepense = {
  id: number | null;
  name: string;
  structure_id: string;
  status: string;
  supplier: string;
  supplier_contact_id: string;
  supplier_contact: string | null;
  vat_included: boolean;
  amount_euros: string;
  vat_rate: string;
  billing_zone: string;
  eu_vat_rate: string;
  supply_nature: string;
  expense_type: string;
  category: string;
  pole_ids: string[];
  payment_type: string;
  invoice_date: string | null;
  payment_date: string | null;
  reimbursed: boolean;
  notes: string;
  notes_html: string;
  // Faux : des notes que l'éditeur ne sait pas garder (vidéo, cadre intégré) ; elles restent telles quelles.
  notes_editable?: boolean;
  lines: LigneSaisie[];
  allocations: VentilationSaisie[];
  justificatifs: { id: number; nom: string }[];
  verrouillee: boolean;
};

export type FormulaireDepense = { valeurs: ValeursDepense; options: OptionsDepense };

// `id` : Modifier ; `dupliquer` : la copie ; ni l'un ni l'autre : une pièce neuve
// (et les listes que les cellules éditables proposent).
// `depuis` : l'id d'un mouvement (Rapprochement : « Créer la dépense depuis ce
// mouvement ») ; la pièce neuve part de ses libellés, de ses dates et de son TTC.
export function useFormulaireDepense({
  id = null,
  dupliquer = null,
  depuis = null,
  actif = true,
}: { id?: number | null; dupliquer?: number | null; depuis?: number | null; actif?: boolean } = {}) {
  const p = new URLSearchParams();
  if (id) p.set("id", String(id));
  if (dupliquer) p.set("duplicate", String(dupliquer));
  if (depuis && !id && !dupliquer) p.set("from_transaction", String(depuis));
  const q = p.toString();
  return useQuery<FormulaireDepense>({
    queryKey: ["administratif", "formulaire-depense", id, dupliquer, depuis],
    queryFn: ({ signal }) => api<{ formulaire: FormulaireDepense }>(`/my/administration/expenses/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.formulaire),
    enabled: actif,
    staleTime: id ? 0 : 60_000,
  });
}

export function enregistrerDepense(id: number | null, corps: Record<string, unknown>) {
  return api<{ depense: FicheDepense }>(id ? `/my/administration/expenses/${id}` : "/my/administration/expenses", {
    method: id ? "PATCH" : "POST",
    body: corps,
  }).then((r) => r.depense);
}

export function supprimerDepense(id: number, motif: string) {
  return api<void>(`/my/administration/expenses/${id}`, { method: "DELETE", body: motif ? { reason: motif } : {} });
}

export function retirerJustificatif(id: number, attachmentId: number) {
  return api<{ depense: FicheDepense }>(`/my/administration/expenses/${id}/receipts/${attachmentId}`, { method: "DELETE" }).then((r) => r.depense);
}

// ── Les Recettes (sur le patron des Dépenses) ────────────────────────────────

export type LigneRecette = JustificatifLigne & {
  id: number;
  date: string | null;
  number: string | null;
  allocation: boolean;
  pole: { id: number; nom: string; couleur: string } | null;
  amount_excl_vat: number;
  category: string | null;
  name: string | null;
  // Le client, dont la fiche s'ouvre (v1 « fournisseur »).
  client: { nom: string; url: string } | null;
  especes: boolean;
  project: string[];
  vat_rate: string;
  multi_taux: boolean;
  cloture: ExerciceClos | null;
  status: { cle: string; libelle: string };
  received_at: string | null;
  payment_method: string;
  total_incl_vat: number;
  // La part reversée au fonctionnement de l'ASBL, en cents.
  contribution: number | null;
  valeurs: {
    name: string;
    category: string;
    date: string | null;
    received_at: string | null;
    contact_id: string | null;
    pole_id: string | null;
    project_id: string | null;
    plusieurs_projets: boolean;
    amount_excl_vat: string;
    total_incl_vat: string;
    vat_rate: string;
    status: string;
    payment_method: string;
  };
};

export type ListeRecettes = ListePieces<LigneRecette> & { liens: { nouvelle: string } };

export type FicheRecette = {
  id: number;
  numero: string | null;
  statut: { cle: string; libelle: string };
  client: { nom: string; url: string } | null;
  especes: boolean;
  libelle: string | null;
  ttc_cents: number;
  ht_cents: number;
  tva_cents: number;
  taux: string;
  contribution_cents: number | null;
  // Sa facture de vente et son envoi (Peppol, email…), ou de quoi l'émettre.
  facture: { libelle: string; url: string; avoir: boolean; envoi: { canal: string | null; statut: { cle: string; libelle: string } | null } | null } | null;
  emettre_facture: string | null;
  peppol: boolean;
  lignes: { libelle: string | null; taux: string; ht_cents: number }[];
  date: string | null;
  date_encaissement: string | null;
  mode_encaissement: string;
  categorie: string | null;
  rubrique: string | null;
  pole: { id: number; nom: string; couleur: string } | null;
  structure: string | null;
  inscriptions: boolean;
  ventilation: { projet: string | null; montant_cents: number }[];
  justificatifs: { id: number; nom: string; url: string; type?: string }[];
  justificatif_requis: boolean;
  origine_interne: string | null;
  mouvements: FicheDepense["mouvements"];
  soldee: boolean;
  comptes: Compte[];
  verrouillee: boolean;
  suppression: { possible: boolean; motif_requis: boolean; refus: string | null };
  journal: EvenementJournal[];
  liens: { page: string; dupliquer_facture: string | null };
};

export function requeteRecettes(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of FILTRES_DEPENSES) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/revenues${q ? `?${q}` : ""}`;
}

export function useRecettes(params: URLSearchParams, actif: boolean) {
  const chemin = requeteRecettes(params);
  return useQuery<ListeRecettes>({
    queryKey: ["administratif", "recettes", chemin],
    queryFn: ({ signal }) => api<{ administratif_recettes: ListeRecettes }>(chemin, { signal }).then((r) => r.administratif_recettes),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useRecette(id: number | null) {
  return useQuery<FicheRecette>({
    queryKey: ["administratif", "recette", id],
    queryFn: ({ signal }) => api<{ recette: FicheRecette }>(`/my/administration/revenues/${id}`, { signal }).then((r) => r.recette),
    enabled: id !== null,
  });
}

export function enregistrerChampRecette(id: number, champ: string, valeur: string | string[]) {
  return api<{ ligne: LigneRecette }>(`/my/administration/revenues/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.ligne);
}

export type OptionsRecette = {
  structures: Option[];
  statuts: Option[];
  taux: Option[];
  rubriques: Option[];
  encaissements: Option[];
  categories: string[];
  poles: (Option & { couleur: string })[];
};

export type ValeursRecette = {
  id: number | null;
  name: string;
  structure_id: string;
  status: string;
  contact_id: string;
  contact: string | null;
  category: string;
  legal_rubric: string;
  vat_included: boolean;
  amount_euros: string;
  vat_rate: string;
  pole_id: string;
  contribution_euros: string;
  registration_income: boolean;
  payment_method: string;
  date: string | null;
  received_at: string | null;
  notes: string;
  notes_html: string;
  // Faux : des notes que l'éditeur ne sait pas garder (vidéo, cadre intégré) ; elles restent telles quelles.
  notes_editable?: boolean;
  lines: LigneSaisie[];
  allocations: VentilationSaisie[];
  justificatifs: { id: number; nom: string }[];
  verrouillee: boolean;
  peppol: boolean;
};

export type FormulaireRecette = { valeurs: ValeursRecette; options: OptionsRecette };

export function useFormulaireRecette({
  id = null,
  dupliquer = null,
  depuis = null,
  actif = true,
}: { id?: number | null; dupliquer?: number | null; depuis?: number | null; actif?: boolean } = {}) {
  const p = new URLSearchParams();
  if (id) p.set("id", String(id));
  if (dupliquer) p.set("duplicate", String(dupliquer));
  if (depuis && !id && !dupliquer) p.set("from_transaction", String(depuis));
  const q = p.toString();
  return useQuery<FormulaireRecette>({
    queryKey: ["administratif", "formulaire-recette", id, dupliquer, depuis],
    queryFn: ({ signal }) => api<{ formulaire: FormulaireRecette }>(`/my/administration/revenues/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.formulaire),
    enabled: actif,
    staleTime: id ? 0 : 60_000,
  });
}

export function enregistrerRecette(id: number | null, corps: Record<string, unknown>) {
  return api<{ recette: FicheRecette }>(id ? `/my/administration/revenues/${id}` : "/my/administration/revenues", {
    method: id ? "PATCH" : "POST",
    body: corps,
  }).then((r) => r.recette);
}

export function supprimerRecette(id: number, motif: string) {
  return api<void>(`/my/administration/revenues/${id}`, { method: "DELETE", body: motif ? { reason: motif } : {} });
}

export function retirerJustificatifRecette(id: number, attachmentId: number) {
  return api<{ recette: FicheRecette }>(`/my/administration/revenues/${id}/receipts/${attachmentId}`, { method: "DELETE" }).then((r) => r.recette);
}

// ── Les Mouvements (le grand livre) ──────────────────────────────────────────
// La coquille et les colonnes viennent de /my/administration/transactions ; les
// rangées, onglets, totaux, la cellule et les gestes, de l'API du grand livre
// (/administratio/transactions, #76).

export type CompteMouvement = { id: number; name: string; kind: string };

export type LigneMouvement = {
  id: number;
  date: string | null;
  // Signé, en cents : positif pour une entrée.
  amount_cents: number;
  counterpart: string | null;
  memo: string | null;
  category: string | null;
  status: "unmatched" | "matched" | "ignored";
  source: string;
  cash_account_id: number;
  reconciled_document_type: string | null;
  reconciled_document_id: number | null;
  direction: "in" | "out";
  source_kind: "bank" | "cash" | "manual";
  cash_account: CompteMouvement | null;
  reconciled_document: { type: string; id: number; name: string | null; url: string | null } | null;
  // Pourquoi la date, le compte et le montant ne bougent pas.
  frozen: "bank" | "cash_piece" | "reconciled" | null;
  fiscal_locked: boolean;
  edit_fields: string[];
  deletable: boolean;
};

type GrandLivre = {
  transactions: LigneMouvement[];
  accounts: CompteMouvement[];
  year: number | null;
  tab: string | null;
  counts_by_tab: Record<string, number>;
  count_all: number;
  totals: { count: number; credit_cents: number; debit_cents: number };
  category_labels: string[];
  cap?: number;
  capped?: boolean;
};

export type ListeMouvements = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  colonnes: Colonnes;
  lignes: LigneMouvement[];
  comptes: CompteMouvement[];
  onglets: { cle: string | null; libelle: string; nombre: number }[];
  filtres: { status: string | null; q: string | null; cash_account_id: string | null; actifs: boolean };
  totaux: GrandLivre["totals"];
  categories: string[];
  aucun: boolean;
  plafond: number | null;
  tronque: boolean;
};

const ONGLETS_MOUVEMENTS: [string, string][] = [
  ["to_reconcile", "À rapprocher"],
  ["reconciled", "Rapprochés"],
  ["ignored", "Écartés"],
  ["cash", "Caisse"],
];

// `status` dans l'adresse (comme la v1), `tab` pour l'API du grand livre.
export function useMouvements(params: URLSearchParams, actif: boolean) {
  const cadre = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) if (params.get(cle)) cadre.set(cle, params.get(cle)!);
  const status = ONGLETS_MOUVEMENTS.some(([c]) => c === params.get("status")) ? params.get("status") : null;
  const q = params.get("q")?.trim() || null;
  const compte = params.get("cash_account_id") || null;
  return useQuery<ListeMouvements>({
    queryKey: ["administratif", "mouvements", cadre.toString(), status, q, compte],
    queryFn: async ({ signal }) => {
      const c = await api<{ administratif_mouvements: Pick<ListeMouvements, "contexte" | "barre" | "colonnes"> }>(
        `/my/administration/transactions${cadre.toString() ? `?${cadre}` : ""}`,
        { signal },
      ).then((r) => r.administratif_mouvements);
      const p = new URLSearchParams({ all: "true" });
      if (c.contexte.exercice) p.set("year", String(c.contexte.exercice));
      if (status) p.set("tab", status);
      if (q) p.set("q", q);
      if (compte) p.set("cash_account_id", compte);
      const g = await api<GrandLivre>(`/administratio/transactions?${p}`, { signal });
      return {
        ...c,
        lignes: g.transactions,
        comptes: g.accounts,
        onglets: [{ cle: null, libelle: "Tous", nombre: g.count_all }, ...ONGLETS_MOUVEMENTS.map(([cle, libelle]) => ({ cle, libelle, nombre: g.counts_by_tab[cle] ?? 0 }))],
        filtres: { status, q, cash_account_id: compte, actifs: Boolean(q || compte) },
        totaux: g.totals,
        categories: g.category_labels,
        aucun: g.count_all === 0 && !q && !compte,
        plafond: g.cap ?? null,
        tronque: Boolean(g.capped),
      };
    },
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export type FicheMouvement = LigneMouvement & {
  exercice_cloture: string | null;
  journal: EvenementJournal[];
  suppression: { possible: boolean; motif_requis: boolean; refus: string | null };
};

export function useMouvement(id: number | null) {
  return useQuery<FicheMouvement>({
    queryKey: ["administratif", "mouvement", id],
    queryFn: ({ signal }) =>
      Promise.all([
        api<{ transaction: LigneMouvement }>(`/administratio/transactions/${id}`, { signal }),
        api<{ mouvement: Omit<FicheMouvement, keyof LigneMouvement> & { id: number } }>(`/my/administration/transactions/${id}`, { signal }),
      ]).then(([l, m]) => ({ ...l.transaction, ...m.mouvement })),
    enabled: id !== null,
  });
}

export function enregistrerChampMouvement(id: number, champ: string, valeur: string | string[]) {
  return api<{ transaction: LigneMouvement }>(`/administratio/transactions/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.transaction);
}

export function creerMouvement(corps: Record<string, unknown>) {
  return api<{ transaction: { id: number } }>("/administratio/transactions", { method: "POST", body: corps }).then((r) => r.transaction);
}

export function modifierMouvement(id: number, corps: Record<string, unknown>) {
  return api<{ transaction: { id: number } }>(`/administratio/transactions/${id}`, { method: "PATCH", body: corps }).then((r) => r.transaction);
}

export function supprimerMouvement(id: number, motif: string) {
  return api<void>(`/administratio/transactions/${id}`, { method: "DELETE", body: motif ? { reason: motif } : {} });
}

// Écarter (frais bancaires, virement interne…) ou remettre dans la file à rapprocher.
export function ecarterMouvement(id: number, ecarter: boolean) {
  return api<unknown>(`/administratio/transactions/${id}/${ecarter ? "ignore" : "restore"}`, { method: "POST" });
}

// Les refus du grand livre, en clair.
export function messageRefusMouvement(r: Refus, defaut?: string): string {
  if (r.code === "movement_frozen") return "Ce mouvement garde sa date, son compte et son montant (banque, pièce en espèces ou rapprochement).";
  if (r.code === "movement_reconciled") return "Ce mouvement est rapproché d'une pièce : défais d'abord le rapprochement.";
  if (r.code === "cash_piece_movement") return "Ce mouvement est né d'une pièce payée en espèces : il suit sa pièce.";
  if (r.code === "movement_not_ignored") return "Ce mouvement n'est pas écarté.";
  if (r.code === "movement_ignored") return "Ce mouvement est écarté : remets-le en attente avant d'en créer une pièce.";
  if (r.code === "direction_mismatch") return "Ce mouvement va dans l'autre sens : une dépense se crée depuis une sortie, une recette depuis une entrée.";
  return messageRefus(r, defaut);
}

// Les listes cherchées des champs Client, Fournisseur et Projet : une liste de
// données dynamiques se cherche, l'écran ne reçoit que ce qu'on tape.
export type GroupeOptions = { libelle: string | null; options: Option[] };

export function chercherContacts(q: string, signal?: AbortSignal): Promise<GroupeOptions[]> {
  return api<{ contacts: Option[] }>(`/my/administration/contacts?${new URLSearchParams({ q })}`, { signal }).then((r) => [{ libelle: null, options: r.contacts }]);
}

// The planned costs still open of an Academy session, for an expense put on it
// (« Cette dépense était-elle prévue ? »); empty for any other project.
export type OpenBudgetLine = {
  id: string;
  label: string;
  planned_cents: number;
  real_cents: number;
  remaining_cents: number;
  supplier: string | null;
  supplier_contact_id: number | null;
};

export function useOpenBudgetLines(projectId: string, expenseId: number | null) {
  return useQuery({
    queryKey: ["administratif", "budget-lines", projectId, expenseId],
    queryFn: ({ signal }) => {
      const params = new URLSearchParams({ project_id: projectId });
      if (expenseId) params.set("expense_id", String(expenseId));
      return api<{ budget_lines: OpenBudgetLine[] }>(`/my/administration/budget_lines?${params}`, { signal }).then((r) => r.budget_lines);
    },
    enabled: projectId !== "",
  });
}

// Créer une organisation à la volée depuis un champ Client ou Fournisseur.
export function creerContact(label: string): Promise<Option> {
  return api<{ contact: Option }>("/my/administration/contacts", { method: "POST", body: { label } }).then((r) => r.contact);
}

// `ventiles` : les seuls projets déjà ventilés sur les dépenses ou les recettes
// (le filtre « Projet ventilé »).
export function chercherProjets(q: string, signal?: AbortSignal, ventiles?: "depenses" | "recettes"): Promise<GroupeOptions[]> {
  const params = new URLSearchParams({ q });
  if (ventiles) params.set("allocated", ventiles);
  return api<{ groupes: GroupeOptions[] }>(`/my/administration/projects?${params}`, { signal }).then((r) => r.groupes);
}

// ── Le Rapprochement ─────────────────────────────────────────────────────────
// La coquille vient de /my/administration/reconciliation ; la file, ses
// propositions notées, les vues écartés et rapprochés et la recherche, de
// /administratio/reconciliation (A6) ; les gestes, de /administratio/transactions/:id/….

export type VueRapprochement = "to_process" | "ignored" | "reconciled";

export type PropositionRapprochement = {
  kind: "expense" | "revenue" | "km" | "payment" | "vat_declaration";
  id: number;
  title: string;
  date: string | null;
  counterparty: string | null;
  reference?: string | null;
  status: string | null;
  amount_cents: number;
  // Montant de la pièce moins celui du mouvement.
  amount_gap_cents: number;
  level?: "sur" | "probable" | "faible";
  reasons?: string[];
  warnings?: string[];
  obvious?: boolean;
  settled?: boolean;
  url: string | null;
  action: { method: "POST"; path: string; params: Record<string, string | number> };
};

export type MouvementARapprocher = {
  id: number;
  date: string;
  amount_cents: number;
  counterpart: string | null;
  memo: string | null;
  status: string;
  direction: "in" | "out";
  cash_account: CompteMouvement | null;
  fiscal_locked: boolean;
  ready?: boolean;
  hint?: { level: "sur" | "piste" | "faible" | "aucune"; leads: number };
  create_document?: "expense" | "revenue";
  propositions?: PropositionRapprochement[];
  reconciled_document?: { type: string; id: number; name: string | null; url: string | null } | null;
};

export type FileRapprochement = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  view: VueRapprochement;
  counts: { to_process: number; ignored: number; reconciled: number };
  total_open_cents: number;
  months: string[];
  accounts: CompteMouvement[];
  filtered: boolean;
  ready_count?: number;
  total_count: number;
  page: number;
  pages: number;
  movements: MouvementARapprocher[];
};

export const VUES_RAPPROCHEMENT: Record<string, VueRapprochement> = { a_traiter: "to_process", ecartes: "ignored", rapproches: "reconciled" };

// `status` dans l'adresse (rien : à traiter ; ecartes, rapproches), comme les
// onglets des autres écrans ; les filtres q, compte, sens, mois ; la page.
export function useRapprochement(params: URLSearchParams, actif: boolean) {
  const cadre = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) if (params.get(cle)) cadre.set(cle, params.get(cle)!);
  const vue = VUES_RAPPROCHEMENT[params.get("status") ?? ""] ?? "to_process";
  const filtres = new URLSearchParams({ view: vue });
  for (const [adresse, api] of [["q", "q"], ["account", "account_id"], ["direction", "direction"], ["month", "month"], ["page", "page"]] as const) {
    const v = params.get(adresse)?.trim();
    if (v) filtres.set(api, v);
  }
  return useQuery<FileRapprochement>({
    queryKey: ["administratif", "rapprochement", cadre.toString(), filtres.toString()],
    queryFn: async ({ signal }) => {
      const c = await api<{ administratif_rapprochement: Pick<FileRapprochement, "contexte" | "barre"> }>(
        `/my/administration/reconciliation${cadre.toString() ? `?${cadre}` : ""}`,
        { signal },
      ).then((r) => r.administratif_rapprochement);
      if (c.contexte.exercice) filtres.set("year", String(c.contexte.exercice));
      const f = await api<Omit<FileRapprochement, "contexte" | "barre">>(`/administratio/reconciliation?${filtres}`, { signal });
      return { ...c, ...f };
    },
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

// « Chercher une autre pièce » : dépenses et recettes ouvertes, tous montants.
export function chercherPieces(transactionId: number, q: string) {
  return api<{ results: PropositionRapprochement[] }>(`/administratio/reconciliation/search?${new URLSearchParams({ transaction_id: String(transactionId), q })}`).then(
    (r) => r.results,
  );
}

// One incoming transfer shared among several registrations of an activity: the
// activities with a balance to collect, and who owes what.
export type OpenRegistration = {
  participant_id: number;
  name: string;
  companions: string[];
  expected_cents: number;
  paid_cents: number;
  due_cents: number;
  // Named in the counterparty or the memo of the movement.
  named: boolean;
  url: string | null;
};
export type OpenSession = { id: number; name: string; starts_on: string | null; named_count: number; registrations: OpenRegistration[] };
export type RegistrationPart = { participant_id: number; amount_cents: number };

export function useOpenRegistrations(transactionId: number, enabled: boolean) {
  return useQuery<OpenSession[]>({
    queryKey: ["administratif", "rapprochement", "registrations", transactionId],
    queryFn: ({ signal }) =>
      api<{ sessions: OpenSession[] }>(`/administratio/reconciliation/registrations?transaction_id=${transactionId}`, { signal }).then((r) => r.sessions),
    enabled,
  });
}

export function reconcileRegistrations(transactionId: number, registrations: RegistrationPart[]) {
  return api<unknown>(`/administratio/transactions/${transactionId}/reconcile_registrations`, { method: "POST", body: { registrations } });
}

// Le geste d'une proposition (rapprocher, payer une note km, encaisser une
// inscription) : le chemin et les paramètres viennent de l'API.
export function rapprocher(p: PropositionRapprochement) {
  return api<unknown>(p.action.path, { method: "POST", body: p.action.params });
}

// Rapprocher un mouvement d'une pièce qu'on vient de créer depuis lui : le même
// geste que « Rapprocher » d'une proposition (mêmes gardes : sens, exercice clôturé).
export function rapprocherPiece(mouvement: number, type: "Expense" | "Revenue", pieceId: number) {
  return api<unknown>(`/administratio/transactions/${mouvement}/reconcile`, { method: "POST", body: { document_type: type, document_id: pieceId } });
}

export function defaireRapprochement(id: number) {
  return api<unknown>(`/administratio/transactions/${id}/reconcile`, { method: "DELETE" });
}

export function messageRefusRapprochement(r: Refus): string {
  if (r.code === "direction_mismatch") return "Cette pièce attend un mouvement dans l'autre sens : une dépense se rapproche d'une sortie, une recette d'une entrée.";
  if (r.code === "document_already_reconciled") return "Cette pièce est déjà rapprochée d'un autre mouvement.";
  if (r.code === "document_not_found") return "Cette pièce n'existe plus ou n'est pas de ce hub.";
  if (r.code === "movement_not_reconciled") return "Ce mouvement n'est plus rapproché.";
  return messageRefusMouvement(r, "Le rapprochement n'a pas abouti. Réessaie.");
}
