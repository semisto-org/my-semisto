import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns, Option } from "./administration";

// Les Subsides d'Administratif (GET /my/administration/subsidies), réservés à la
// lentille `administratio` : les subsides d'UNE structure (accordé, reçu, à
// recevoir, justifié, à justifier, l'échéance du rapport), la fiche du
// tiroir avec ses tranches (recettes) et ses dépenses justifiées, et les
// gestes de la v1 : créer, modifier, supprimer, une cellule, relier, détacher.

export type SubsidyReport = { etat: "done" | "late" | "soon" | "later"; libelle: string };

export type SubsidyRow = {
  id: number;
  title: string;
  funder: string | null;
  reference: string | null;
  project: { id: number; name: string } | null;
  pole: string | null;
  status: Option;
  granted_cents: number;
  received_cents: number;
  to_receive_cents: number;
  justified_cents: number;
  to_justify_cents: number;
  decided_on: string | null;
  report_due_on: string | null;
  report: SubsidyReport | null;
};

export type SubsidyList = Pick<AdministrationHome, "contexte" | "barre"> & {
  subtitle: string;
  en_cours: { granted_cents: number; received_cents: number; to_receive_cents: number };
  colonnes: Columns;
  lignes: SubsidyRow[];
  totaux: { nombre: number; granted_cents: number; received_cents: number; to_receive_cents: number; justified_cents: number; to_justify_cents: number };
  options: { structures: { id: number; nom: string }[]; statuses: Option[]; poles: Option[] };
  vide: string | null;
  help: string;
};

export type SubsidyDocument = {
  id: number;
  nom: string;
  reference: string;
  date: string;
  amount_cents: number;
  categorie: string | null;
  // Les tranches seulement.
  received?: boolean;
  subsidies_section?: boolean;
};

export type SubsidyKind = "installments" | "expenses";

export type SubsidyRecord = SubsidyRow & {
  structure: { id: number; nom: string };
  funder_id: number | null;
  funder_name: string | null;
  project_id: number | null;
  pole_id: number | null;
  announced_cents: number;
  period_starts_on: string | null;
  period_ends_on: string | null;
  reported_on: string | null;
  notes: string | null;
  installments: SubsidyDocument[];
  expenses: SubsidyDocument[];
  candidates: Record<SubsidyKind, SubsidyDocument[]>;
};

export function subsidyQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/subsidies${q ? `?${q}` : ""}`;
}

export function useSubsidies(params: URLSearchParams, active: boolean) {
  const path = subsidyQuery(params);
  return useQuery<SubsidyList>({
    queryKey: ["administratif", "subsides", path],
    queryFn: ({ signal }) => api<{ administration_subsidies: SubsidyList }>(path, { signal }).then((r) => r.administration_subsidies),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useSubsidy(id: number | null) {
  return useQuery<SubsidyRecord>({
    queryKey: ["administratif", "subside", id],
    queryFn: ({ signal }) => api<{ subside: SubsidyRecord }>(`/my/administration/subsidies/${id}`, { signal }).then((r) => r.subside),
    enabled: id !== null,
  });
}

// Les champs du formulaire v1 ; le montant accordé part tel qu'on l'a tapé,
// le serveur le lit strictement (« 12,345 » est refusé, jamais arrondi).
export type SubsidyInput = {
  title: string;
  structure_id: string;
  funder_id: string;
  funder_name: string;
  reference: string;
  status: string;
  granted_euros: string;
  decided_on: string;
  period_starts_on: string;
  period_ends_on: string;
  report_due_on: string;
  reported_on: string;
  project_id: string;
  pole_id: string;
  notes: string;
};

type Answer = { subside: SubsidyRecord; message: string };

export const createSubsidy = (input: SubsidyInput) => api<Answer>("/my/administration/subsidies", { method: "POST", body: input });
export const editSubsidy = (id: number, input: SubsidyInput) => api<Answer>(`/my/administration/subsidies/${id}`, { method: "PATCH", body: input });
export const deleteSubsidy = (id: number) => api<{ message: string }>(`/my/administration/subsidies/${id}`, { method: "DELETE" });

export const subsidyField = (id: number, field: string, value: string | string[]) =>
  api<{ ligne: SubsidyRow }>(`/my/administration/subsidies/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.ligne);

export const linkRecords = (id: number, kind: SubsidyKind, ids: number[]) =>
  api<Answer & { refus: { nom: string; messages: string[] }[] }>(`/my/administration/subsidies/${id}/records`, { method: "POST", body: { sorte: kind, ids } });

export const detachRecord = (id: number, kind: SubsidyKind, record: number) =>
  api<Answer>(`/my/administration/subsidies/${id}/records/${kind}/${record}`, { method: "DELETE" });
