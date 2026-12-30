import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif } from "./administratif";

// L'Échéancier d'Administratif (GET /my/administration/deadlines), réservé à
// la lentille `administratio` : les obligations d'UNE structure pour UN
// exercice, calculées comme en v1 (`AdministrativeCalendar`). Les types
// suivent l'entrée OpenAPI de la même route.

export type EtatEcheance = "done" | "late" | "soon" | "todo" | "not_applicable";

export type Echeance = {
  id: string;
  cle: string;
  periode: string;
  titre: string;
  detail: string | null;
  aide: string | null;
  echeance: string | null;
  etat: EtatEcheance;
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

export type ContenuEcheancier = {
  structure: { id: number; nom: string } | null;
  exercice: { annee: number; libelle: string; du: string | null; au: string | null };
  sous_titre: string;
  aucune_structure: string | null;
  franchise: string | null;
  compteurs: { faites: number; a_faire: number; en_retard: number; sans_objet: number; progression: number };
  prochaine: { id: string; titre: string; echeance: string | null } | null;
  mois: { cle: string; libelle: string; echeances: Echeance[] }[];
  ecartees: { cle: string; libelle: string; ligne_id: number | null }[];
};

export type Echeancier = Pick<AccueilAdministratif, "contexte" | "barre"> & ContenuEcheancier;

export type ReponseEcriture = { echeancier: ContenuEcheancier; message: string };

// L'adresse de l'écran garde ses filtres (structure, exercice) ; l'échéance
// ouverte dans le tiroir et le formulaire d'ajout n'y vont pas.
export function requeteEcheancier(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/deadlines${q ? `?${q}` : ""}`;
}

export function useEcheancier(params: URLSearchParams, actif: boolean) {
  const chemin = requeteEcheancier(params);
  return useQuery<Echeancier>({
    queryKey: ["administratif", "echeancier", chemin],
    queryFn: ({ signal }) => api<{ echeancier: Echeancier }>(chemin, { signal }).then((r) => r.echeancier),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export const toutes = (e: ContenuEcheancier) => e.mois.flatMap((m) => m.echeances);

type Etat = { status: "done" | "not_applicable" | "todo"; done_on?: string; notes?: string };

// Un état posé sur une échéance : une échéance propre se modifie (PATCH de sa
// ligne) ; une obligation du catalogue reçoit son état pour l'exercice (POST,
// qui reprend la ligne si elle existe), comme les gestes de la v1.
export function poserEtat(structureId: number, annee: number, e: Echeance, etat: Etat) {
  if (e.propre && e.ligne_id) return modifierLigne(e.ligne_id, etat);
  return api<ReponseEcriture>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: e.cle, year: annee, period: e.periode, ...etat },
  });
}

// « Ne concerne pas la structure » : sans objet pour tous les exercices.
export function ecarter(structureId: number, annee: number, cle: string) {
  return api<ReponseEcriture>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: cle, year: 0, period: "", status: "not_applicable", fiscal_year: annee },
  });
}

export function ajouterEcheance(structureId: number, annee: number, v: { title: string; due_on: string; notes: string }) {
  return api<ReponseEcriture>("/my/administration/deadlines", {
    method: "POST",
    body: { structure_id: structureId, key: "custom", year: annee, ...v },
  });
}

export function modifierLigne(id: number, champs: Partial<Etat> & { title?: string; due_on?: string }) {
  return api<ReponseEcriture>(`/my/administration/deadlines/${id}`, { method: "PATCH", body: champs });
}

// Retirer la ligne : l'obligation redevient ce que les données en disent (ou
// l'exclusion est levée) ; une échéance propre est supprimée.
export function retirerLigne(id: number, annee: number) {
  return api<ReponseEcriture>(`/my/administration/deadlines/${id}?fiscal_year=${annee}`, { method: "DELETE" });
}
