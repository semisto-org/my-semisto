import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome } from "./administration";

// L'Échéancier d'Administratif (GET /my/administration/deadlines), réservé à
// la lentille `administratio` : les obligations d'UNE structure pour UN
// exercice, calculées comme en v1 (`AdministrativeCalendar`). Les types
// suivent l'entrée OpenAPI de la même route.

export type DueDateState = "done" | "late" | "soon" | "todo" | "not_applicable";

export type DueDate = {
  id: string;
  cle: string;
  periode: string;
  titre: string;
  detail: string | null;
  aide: string | null;
  echeance: string | null;
  etat: DueDateState;
  etat_libelle: string;
  source: "data" | "manual" | null;
  provenance: string | null;
  fait_le: string | null;
  fait_par: string | null;
  note: string | null;
  propre: boolean;
  ligne_id: number | null;
  lien: string | null;
  gestes: { fait: boolean; sans_objet: boolean; ecarter: boolean; rouvrir: boolean; supprimer: boolean; modifier: boolean };
};

export type ScheduleContent = {
  structure: { id: number; nom: string } | null;
  exercice: { annee: number; libelle: string; du: string | null; au: string | null };
  sous_titre: string;
  aucune_structure: string | null;
  franchise: string | null;
  compteurs: { faites: number; a_faire: number; en_retard: number; sans_objet: number; progression: number };
  prochaine: { id: string; titre: string; echeance: string | null } | null;
  mois: { cle: string; libelle: string; echeances: DueDate[] }[];
  ecartees: { cle: string; libelle: string; ligne_id: number | null }[];
};

export type Schedule = Pick<AdministrationHome, "contexte" | "barre"> & ScheduleContent;

export type WritingAnswer = { echeancier: ScheduleContent; message: string };

// L'adresse de l'écran garde ses filtres (structure, exercice) ; l'échéance
// ouverte dans le tiroir et le formulaire d'ajout n'y vont pas.
export function scheduleQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/deadlines${q ? `?${q}` : ""}`;
}

export function useSchedule(params: URLSearchParams, active: boolean) {
  const path = scheduleQuery(params);
  return useQuery<Schedule>({
    queryKey: ["administratif", "echeancier", path],
    queryFn: ({ signal }) => api<{ echeancier: Schedule }>(path, { signal }).then((r) => r.echeancier),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export const all = (e: ScheduleContent) => e.mois.flatMap((m) => m.echeances);

type State = { status: "done" | "not_applicable" | "todo"; done_on?: string; notes?: string };

// Un état posé sur une échéance : une échéance propre se modifie (PATCH de sa
// ligne) ; une obligation du catalogue reçoit son état pour l'exercice (POST,
// qui reprend la ligne si elle existe), comme les gestes de la v1.
export function setState(structureId: number, year: number, e: DueDate, state: State) {
  if (e.propre && e.ligne_id) return editRow(e.ligne_id, state);
  return api<WritingAnswer>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: e.cle, year: year, period: e.periode, ...state },
  });
}

// « Ne concerne pas la structure » : sans objet pour tous les exercices.
export function dismiss(structureId: number, year: number, key: string) {
  return api<WritingAnswer>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: key, year: 0, period: "", status: "not_applicable", fiscal_year: year },
  });
}

export function addDueDate(structureId: number, year: number, v: { title: string; due_on: string; notes: string }) {
  return api<WritingAnswer>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: "custom", year: year, ...v },
  });
}

export function editRow(id: number, fields: Partial<State> & { title?: string; due_on?: string }) {
  return api<WritingAnswer>(`/my/administration/deadlines/${id}`, { method: "PATCH", body: fields });
}

// Retirer la ligne : l'obligation redevient ce que les données en disent (ou
// l'exclusion est levée) ; une échéance propre est supprimée.
export function removeRow(id: number, year: number) {
  return api<WritingAnswer>(`/my/administration/deadlines/${id}?fiscal_year=${year}`, { method: "DELETE" });
}
