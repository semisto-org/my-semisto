import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns } from "./administration";

// Les factures d'achat reçues par Peppol (GET /my/administration/peppol et
// /peppol/:id), réservées à la lentille `administratio`. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type Payment = { payee: boolean; libelle: string };
export type Status = { cle: string; libelle: string };
export type ExpenseLink = { id: number; nom: string; url: string };

export type ToProcessRow = {
  id: number;
  date: string | null;
  fournisseur: string;
  tva: string | null;
  numero: string | null;
  objet: string | null;
  ttc_cents: number;
  note_de_credit: boolean;
  paiement: Payment;
  pdf: boolean;
};

export type ProcessedRow = {
  id: number;
  date: string | null;
  nom: string;
  fournisseur: string | null;
  numero: string | null;
  statut: Status;
  par: string | null;
  traitee_le: string | null;
  ttc_cents: number;
  note_de_credit: boolean;
  depense: ExpenseLink | null;
  remettre: boolean;
};

export type PeppolView = "to_process" | "processed";

export type PeppolList = Pick<AdministrationHome, "contexte" | "barre"> & {
  vue: PeppolView;
  compteurs: { a_traiter: number; traitees: number };
  colonnes: Columns;
  lignes: (ToProcessRow | ProcessedRow)[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { ttc_cents: number };
};

export type CandidateExpense = {
  id: number;
  nom: string;
  date: string | null;
  ecart: string | null;
  fournisseur: string | null;
  reference: string | null;
  statut: Status;
  ttc_cents: number;
  ecart_cents: number;
  justifiee: boolean;
  url: string;
  // Le message de l'exercice clôturé qui la fige, ou null.
  verrou: string | null;
};

export type Proposal = CandidateExpense & {
  niveau: { cle: "sur" | "probable" | "faible"; libelle: string };
  raisons: string[];
  alertes: string[];
  meilleure: boolean;
};

export type PeppolRecord = {
  id: number;
  nom: string;
  statut: Status;
  date: string | null;
  numero: string | null;
  objet: string | null;
  communication: string | null;
  fournisseur: { nom: string | null; tva: string | null; email: string | null; pays: string | null };
  ht_cents: number;
  tva_cents: number;
  ttc_cents: number;
  groupes_tva: { taux: string; ht_cents: number; tva_cents: number }[];
  note_de_credit: boolean;
  recue: string | null;
  paiement: Payment;
  pdf: { nom: string; url: string } | null;
  traitement: { par: string | null; le: string | null; depense: ExpenseLink | null } | null;
  gestes: { creer: boolean; rattacher: boolean; ecarter: boolean; remettre: boolean };
  // Seulement tant qu'elle attend.
  verrou_creation?: string | null;
  propositions?: Proposal[];
  recherche?: { q: string | null; resultats: CandidateExpense[] };
};

export function peppolQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  if (params.get("view") === "processed") p.set("view", "processed");
  const q = p.toString();
  return `/my/administration/peppol${q ? `?${q}` : ""}`;
}

export function usePeppol(params: URLSearchParams, active: boolean) {
  const path = peppolQuery(params);
  return useQuery<PeppolList>({
    queryKey: ["administratif", "peppol", path],
    queryFn: ({ signal }) => api<{ administratif_peppol: PeppolList }>(path, { signal }).then((r) => r.administratif_peppol),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function usePeppolRecord(id: number | null, q: string) {
  return useQuery<PeppolRecord>({
    queryKey: ["administratif", "peppol-fiche", id, q],
    queryFn: ({ signal }) =>
      api<{ facture: PeppolRecord }>(`/my/administration/peppol/${id}${q ? `?${new URLSearchParams({ q })}` : ""}`, { signal }).then((r) => r.facture),
    enabled: id !== null,
    // Une nouvelle recherche garde la fiche en place ; une autre facture, jamais.
    placeholderData: (before, query) => (query?.queryKey[2] === id ? before : undefined),
  });
}

export type ActionResult = { facture: PeppolRecord; depense?: ExpenseLink; message: string };

export function peppolAction(id: number, action: "create" | "attach" | "dismiss" | "restore", body: Record<string, unknown> = {}) {
  return api<ActionResult>(`/my/administration/peppol/${id}/${action}`, { method: "POST", body: body });
}

export function recordPeppol() {
  return api<{ releve: { recuperees: number; erreurs: number; message: string; a_traiter: number } }>("/my/administration/peppol/fetch", {
    method: "POST",
    body: {},
  }).then((r) => r.releve);
}
