import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes, Option } from "./administratif";

// Les Frais kilométriques d'Administratif (GET /my/administratif/frais-km),
// réservés à la lentille `administratio`. La fiche du tiroir et les gestes
// passent par /administratio/mileage_claims, qui portent les gardes de l'écran
// v1 : un admin du hub voit et décide, un membre voit ses notes.

export type LigneNoteKm = {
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

export type ListeFraisKm = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  filtres: { status: string | null };
  onglets: { cle: string | null; libelle: string; nombre: number }[];
  colonnes: Colonnes;
  lignes: LigneNoteKm[];
  total: number;
  plafond: number;
  tronque: boolean;
  totaux: { amount: number; kilometers: number };
  admin: boolean;
  aucune: boolean;
  avis: string;
};

export type FicheNoteKm = {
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
  expense: { id: number; name: string; total_incl_vat_cents: number; status: string } | null;
  can: { edit: boolean; decide: boolean; pay: boolean; delete: boolean; edit_fields: string[] };
};

export const FILTRES_FRAIS_KM = ["structure_id", "exercice", "status"] as const;

export function requeteFraisKm(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of FILTRES_FRAIS_KM) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administratif/frais-km${q ? `?${q}` : ""}`;
}

export function useFraisKm(params: URLSearchParams, actif: boolean) {
  const chemin = requeteFraisKm(params);
  return useQuery<ListeFraisKm>({
    queryKey: ["administratif", "frais-km", chemin],
    queryFn: ({ signal }) => api<{ administratif_frais_km: ListeFraisKm }>(chemin, { signal }).then((r) => r.administratif_frais_km),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useNoteKm(id: number | null) {
  return useQuery<FicheNoteKm>({
    queryKey: ["administratif", "note-km", id],
    queryFn: ({ signal }) => api<{ mileage_claim: FicheNoteKm }>(`/administratio/mileage_claims/${id}`, { signal }).then((r) => r.mileage_claim),
    enabled: id !== null,
  });
}

const chemin = (id: number, geste = "") => `/administratio/mileage_claims/${id}${geste}`;

export const valider = (id: number) => api<unknown>(chemin(id, "/approve"), { method: "POST" });
export const refuser = (id: number, motif: string) => api<unknown>(chemin(id, "/reject"), { method: "POST", body: { decision_reason: motif } });
export const payer = (id: number, date: string) => api<unknown>(chemin(id, "/mark_paid"), { method: "POST", body: { paid_on: date } });
// v1 `MileageClaimsController#destroy` : l'auteur retire sa note tant qu'elle
// est à valider ; un admin supprime une note sans dépense liée, motif exigé
// (gardé au journal des pièces avec la note entière).
export const supprimer = (id: number, motif: string) => api<void>(chemin(id), { method: "DELETE", body: motif ? { reason: motif } : {} });
// Les saisies partent telles qu'on les a tapées : le serveur les lit comme
// `lireSaisie` ci-dessous, et refuse ce qui ne se lit pas.
export const corriger = (id: number, champs: { period?: string; journey?: string; kilometers?: string; rate_euros?: string }) =>
  api<unknown>(chemin(id), { method: "PATCH", body: champs });

// UNE cellule du tableau (période, trajet, kilomètres), comme la v1.
export const corrigerCellule = (id: number, champ: string, valeur: string) =>
  api<unknown>(chemin(id, "/field"), { method: "PATCH", body: { field: champ, value: valeur } });

// La lecture de `MontantSaisi` côté serveur, pour prévenir avant l'envoi :
// « 95,5 », « 1 234,5 », « 1.234,5 », « 0,42 » se lisent ; avec la virgule et
// le point ensemble, le dernier sépare les décimales ; deux décimales au plus.
// Rend des centièmes (cents pour un tarif), ou null quand rien ne se lit.
export function lireSaisie(texte: string): number | null {
  let t = texte.replace(/[\s  €]/g, "");
  if (!t) return null;
  const virgule = t.lastIndexOf(","), point = t.lastIndexOf(".");
  if (virgule >= 0 && point >= 0) t = virgule > point ? t.replace(/\./g, "").replace(",", ".") : t.replace(/,/g, "");
  else if (virgule >= 0) {
    if (t.split(",").length > 2) return null;
    t = t.replace(",", ".");
  } else if (point >= 0 && t.split(".").length > 2) t = t.replace(/\./g, "");
  if (!/^-?\d+(\.\d{1,2})?$/.test(t)) return null;
  const [entier, decimales = ""] = t.replace("-", "").split(".");
  const centiemes = Number(entier) * 100 + Number(decimales.padEnd(2, "0"));
  return t.startsWith("-") ? -centiemes : centiemes;
}
