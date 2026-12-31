import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns, JournalEvent, Option } from "./administration";

// Les Frais kilométriques d'Administratif (GET /my/administration/mileage),
// réservés à la lentille `administratio`. La fiche du tiroir et les gestes
// passent par /administratio/mileage_claims, qui portent les gardes de l'écran
// v1 : un admin du hub voit et décide, un membre voit ses notes.

export type KmNoteRow = {
  id: number;
  reference: string;
  requester: string | null;
  period: string | null;
  journey: string | null;
  kilometers: number;
  rate_cents: number;
  amount_cents: number;
  status: Option;
  expense: { id: number; name: string } | null;
  created: string;
  amount_locked: boolean;
  edit_fields: string[];
};

export type MileageList = Pick<AdministrationHome, "contexte" | "barre"> & {
  filtres: { status: string | null };
  onglets: { cle: string | null; libelle: string; nombre: number }[];
  colonnes: Columns;
  lignes: KmNoteRow[];
  total: number;
  plafond: number;
  truncated: boolean;
  totaux: { amount: number; kilometers: number };
  admin: boolean;
  aucune: boolean;
  review: string;
};

export type KmNoteRecord = {
  id: number;
  reference: string;
  requester: string;
  requester_display_name: string;
  period: string;
  journey: string | null;
  kilometers: number;
  rate_cents: number;
  amount_cents: number;
  status: string;
  decision_reason: string | null;
  decided_at: string | null;
  decided_by_name: string | null;
  decided_by_system: boolean;
  paid_on: string | null;
  amount_locked: boolean;
  journal: JournalEvent[];
  expense: { id: number; name: string; total_incl_vat_cents: number; status: string } | null;
  can: { edit: boolean; decide: boolean; pay: boolean; delete: boolean; edit_fields: string[] };
};

export const MILEAGE_FILTERS = ["structure_id", "fiscal_year", "status"] as const;

export function mileageQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of MILEAGE_FILTERS) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/mileage${q ? `?${q}` : ""}`;
}

export function useMileage(params: URLSearchParams, active: boolean) {
  const path = mileageQuery(params);
  return useQuery<MileageList>({
    queryKey: ["administratif", "frais-km", path],
    queryFn: ({ signal }) => api<{ administration_mileage: MileageList }>(path, { signal }).then((r) => r.administration_mileage),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useNoteKm(id: number | null) {
  return useQuery<KmNoteRecord>({
    queryKey: ["administratif", "note-km", id],
    queryFn: ({ signal }) => api<{ mileage_claim: KmNoteRecord }>(`/administratio/mileage_claims/${id}`, { signal }).then((r) => r.mileage_claim),
    enabled: id !== null,
  });
}

const path = (id: number, action = "") => `/administratio/mileage_claims/${id}${action}`;

export const validate = (id: number) => api<unknown>(path(id, "/approve"), { method: "POST" });
export const refuse = (id: number, reason: string) => api<unknown>(path(id, "/reject"), { method: "POST", body: { decision_reason: reason } });
export const pay = (id: number, date: string) => api<unknown>(path(id, "/mark_paid"), { method: "POST", body: { paid_on: date } });
// v1 `MileageClaimsController#destroy` : l'auteur retire sa note tant qu'elle
// est à valider ; un admin supprime une note sans dépense liée, motif exigé
// (gardé au journal des pièces avec la note entière).
export const remove = (id: number, reason: string) => api<void>(path(id), { method: "DELETE", body: reason ? { reason: reason } : {} });
// Les saisies partent telles qu'on les a tapées : le serveur les lit comme
// `readAmount` (lib/montantSaisi), et refuse ce qui ne se lit pas.
export const correct = (id: number, fields: { period?: string; journey?: string; kilometers?: string; rate_euros?: string }) =>
  api<unknown>(path(id), { method: "PATCH", body: fields });

// UNE cellule du tableau (période, trajet, kilomètres), comme la v1.
export const correctCell = (id: number, field: string, value: string) =>
  api<unknown>(path(id, "/field"), { method: "PATCH", body: { field: field, value: value } });
