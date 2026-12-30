import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { ApiError, api } from "./client";
import { messageRefus, refusDe, type AccueilAdministratif, type Colonnes, type Option } from "./administratif";

// Les factures de vente d'Administratif : le tableau (GET /my/administration/invoices),
// la fiche (/factures/:id), le formulaire d'un brouillon (/factures/formulaire),
// les gestes d'argent (émettre, envoyer, marquer comme envoyée, note de crédit,
// dupliquer, supprimer) et le message des factures envoyées par courriel
// (/modeles-factures). Les montants sont en cents.

type Coquille = Pick<AccueilAdministratif, "contexte" | "barre">;

export type LigneFacture = {
  id: number;
  kind: "invoice" | "credit_note";
  status: "draft" | "issued";
  number: number | null;
  reference: string | null;
  label: string;
  title: string;
  buyer_name: string | null;
  structure: { id: number; name: string } | null;
  pole: { id: number; name: string } | null;
  issue_date: string | null;
  due_date: string | null;
  amount_excl_vat_cents: number;
  total_incl_vat_cents: number;
  signed_total_incl_vat_cents: number;
  sent: boolean;
  received: boolean;
  delivery_channel: string | null;
  delivery_status: string | null;
  fiscal_locked: boolean;
  edit_fields: string[];
};

export type OngletFacture = { cle: string | null; libelle: string; nombre: number };

export type ListeFactures = Coquille & {
  colonnes: Colonnes;
  lignes: LigneFacture[];
  filtres: { status: string | null; q: string | null };
  onglets: OngletFacture[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { ht_cents: number; ttc_cents: number; emis_ttc_cents: number };
  aucune: boolean;
};

export type LigneSaisieFacture = {
  id?: number | null;
  kind: "item" | "section" | "advance";
  description: string;
  quantity: string;
  unit_price_euros: string;
  vat_rate: string;
  advance_revenue_id?: string | null;
  _destroy?: boolean;
};

export type ValeursFacture = {
  title: string;
  structure_id: string | null;
  contact_id: string | null;
  contact: string | null;
  pole_id: string | null;
  issue_date: string | null;
  due_date: string | null;
  buyer_reference: string;
  note: string;
  prices_include_vat: boolean;
  revenue_id: string | null;
  revenue: string | null;
  lignes: LigneSaisieFacture[];
};

export type Acheteur = {
  id: number;
  nom: string;
  vat_number: string;
  email: string;
  street: string;
  postal_code: string;
  city: string;
  country: string;
  organisation_name: string;
  first_name: string;
  last_name: string;
  adresse_complete: boolean;
  adresse_requise: boolean;
};

export type Actions = {
  update: boolean;
  destroy: boolean;
  issue: boolean;
  credit_note: boolean;
  duplicate: boolean;
  mark_sent: boolean;
  unmark_sent: boolean;
  deliver: boolean;
  refresh_delivery: boolean;
};

export type FicheFacture = {
  id: number;
  kind: "invoice" | "credit_note";
  status: "draft" | "issued";
  number: number | null;
  reference: string | null;
  label: string;
  title: string;
  issue_date: string | null;
  due_date: string | null;
  buyer_reference: string | null;
  note: string | null;
  prices_include_vat: boolean;
  amount_excl_vat_cents: number;
  vat_cents: number;
  total_incl_vat_cents: number;
  sent_at: string | null;
  delivery_channel: string | null;
  delivery_address: string | null;
  delivery_status: string | null;
  deliveries: { channel?: string; address?: string; status?: string; failure?: { message?: string } | null }[] | null;
  delivery_error: string | null;
  structured_communication: string | null;
  buyer: { name: string; vat_number: string; street: string; postal_code: string; city: string; country: string; email: string };
  vat_breakdown: { rate: string; base_cents: number; vat_cents: number }[];
  lines: { id: number; kind: string; description: string; quantity: string; unit_price_cents: number; vat_rate: string; amount_excl_vat_cents: number }[];
  issue_blockers: string[];
  send_blockers: string[];
  structure: { id: number; name: string } | null;
  pole: { id: number; name: string } | null;
  contact: { id: number; name: string } | null;
  revenue: { id: number; name: string; received: boolean; url: string } | null;
  credited_invoice: { id: number; label: string } | null;
  credit_notes: { id: number; label: string; status: string; total_incl_vat_cents: number }[];
  creditable_cents: number | null;
  issue_blocker_codes: string[];
  send_blocker_codes: string[];
  sent_by: { id: number; name: string } | null;
  delivery_checked_at: string | null;
  direct_email: boolean;
  pdf_path: string;
  fiscal_locked: boolean;
  edit_fields: string[];
  actions: Actions;
  valeurs: ValeursFacture;
  acheteur: Acheteur | null;
};

export type FormulaireFacture = {
  structures: Option[];
  poles: Option[];
  taux: Option[];
  taux_defaut: string;
  valeurs: ValeursFacture;
  acheteur: Acheteur | null;
};

export type Acompte = {
  id: number;
  name: string;
  date: string | null;
  total_incl_vat_cents: number;
  lines: { kind: string; description: string; quantity: number | string; unit_price_cents: number; vat_rate: string; advance_revenue_id: number }[];
};

function chemin(params: URLSearchParams) {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year", "status", "q"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/invoices${q ? `?${q}` : ""}`;
}

export function useFactures(params: URLSearchParams, actif: boolean) {
  const c = chemin(params);
  return useQuery<ListeFactures>({
    queryKey: ["administratif", "factures", c],
    queryFn: ({ signal }) => api<{ administratif_factures: ListeFactures }>(c, { signal }).then((r) => r.administratif_factures),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useFacture(id: number | null) {
  return useQuery<FicheFacture>({
    queryKey: ["administratif", "facture", id],
    queryFn: ({ signal }) => api<{ facture: FicheFacture }>(`/my/administration/invoices/${id}`, { signal }).then((r) => r.facture),
    enabled: id !== null,
  });
}

export function useFormulaireFacture(source: { recette?: string | null; dupliquer?: string | null }, actif: boolean) {
  const p = new URLSearchParams();
  if (source.recette) p.set("revenue", source.recette);
  if (source.dupliquer) p.set("duplicate", source.dupliquer);
  const q = p.toString();
  return useQuery<FormulaireFacture>({
    queryKey: ["administratif", "facture-formulaire", q],
    queryFn: ({ signal }) => api<{ formulaire: FormulaireFacture }>(`/my/administration/invoices/form${q ? `?${q}` : ""}`, { signal }).then((r) => r.formulaire),
    enabled: actif,
    gcTime: 0,
  });
}

export function lireAcheteur(id: string, signal?: AbortSignal) {
  return api<{ acheteur: Acheteur }>(`/my/administration/invoices/buyers/${id}`, { signal }).then((r) => r.acheteur);
}

export function lireAcomptes(contactId: string, inclutTva: boolean, factureId: number | null, signal?: AbortSignal) {
  const p = new URLSearchParams({ contact_id: contactId, prices_include_vat: String(inclutTva) });
  if (factureId) p.set("invoice_id", String(factureId));
  return api<{ advances: Acompte[] }>(`/my/administration/invoices/deposits?${p}`, { signal }).then((r) => r.advances);
}

export function enregistrerChampFacture(id: number, champ: string, valeur: string | string[]) {
  return api<{ ligne: LigneFacture }>(`/my/administration/invoices/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.ligne);
}

export function enregistrerFacture(id: number | null, corps: Record<string, unknown>) {
  return api<{ sales_invoice: { id: number } }>(id ? `/my/administration/invoices/${id}` : "/my/administration/invoices", {
    method: id ? "PATCH" : "POST",
    body: corps,
  }).then((r) => r.sales_invoice);
}

export function supprimerFacture(id: number) {
  return api<void>(`/my/administration/invoices/${id}`, { method: "DELETE" });
}

// Les gestes d'argent : chacun renvoie la facture touchée (la note de crédit
// et le duplicata, la nouvelle).
export type GesteFacture = "issue" | "send" | "mark-sent" | "unmark-sent" | "refresh-delivery" | "credit-note" | "duplicate";

export function gesteFacture(id: number, geste: GesteFacture, corps?: Record<string, unknown>) {
  return api<{ sales_invoice: { id: number } }>(`/my/administration/invoices/${id}/${geste}`, { method: "POST", body: corps ?? {} }).then((r) => r.sales_invoice);
}

// ── Le message des factures envoyées par courriel ────────────────────────────

export type ModeleCourriel = { id: number; subject: string; body: string; updated_at: string };
export type PerimetreModele = { id: number; nom: string; modele: ModeleCourriel | null };

export type ListeModeles = Coquille & {
  structures: (PerimetreModele & { poles: PerimetreModele[] })[];
  defaut: { subject: string; body: string };
  variables: string[];
};

export type Apercu = { subject: string; html: string; facture: string | null };

export type FicheModele = { structure_id: number; pole_id: number | null; propre: boolean; subject: string; body: string; apercu: Apercu };

export function useModeles(params: URLSearchParams, actif: boolean) {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return useQuery<ListeModeles>({
    queryKey: ["administratif", "modeles-factures", q],
    queryFn: ({ signal }) =>
      api<{ administratif_modeles_factures: ListeModeles }>(`/my/administration/invoice-templates${q ? `?${q}` : ""}`, { signal }).then((r) => r.administratif_modeles_factures),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useModele(structure: number | null, pole: number | null) {
  const p = new URLSearchParams({ structure_id: String(structure) });
  if (pole) p.set("pole_id", String(pole));
  return useQuery<FicheModele>({
    queryKey: ["administratif", "modele-facture", structure, pole],
    queryFn: ({ signal }) => api<{ modele: FicheModele }>(`/my/administration/invoice-templates/template?${p}`, { signal }).then((r) => r.modele),
    enabled: structure !== null,
    gcTime: 0,
  });
}

export function apercuModele(structure: number, pole: number | null, subject: string, body: string) {
  return api<{ apercu: Apercu }>("/my/administration/invoice-templates/preview", { method: "POST", body: { structure_id: structure, pole_id: pole, subject, body } }).then((r) => r.apercu);
}

export function enregistrerModele(structure: number, pole: number | null, subject: string, body: string) {
  return api<{ modele: ModeleCourriel }>("/my/administration/invoice-templates", { method: "PUT", body: { structure_id: structure, pole_id: pole, subject, body } }).then((r) => r.modele);
}

export function reinitialiserModele(structure: number, pole: number | null) {
  return api<void>("/my/administration/invoice-templates", { method: "DELETE", body: { structure_id: structure, pole_id: pole } });
}

// Le texte d'un refus : le message du serveur (prise d'identité, accès), sinon
// les messages de l'écriture, sinon la phrase par défaut.
export function texteRefus(e: unknown, defaut?: string): string {
  if (e instanceof ApiError) {
    const corps = (e.details as { error?: { message?: string } }).error;
    if (corps?.message) return corps.message;
    if (e.code === "screen_only") return "Ce geste se fait depuis l'écran, pas avec un jeton.";
    if (e.code === "issued_invoice_frozen") return "Une facture émise ne se modifie plus : crée une note de crédit.";
  }
  return messageRefus(refusDe(e), defaut);
}

