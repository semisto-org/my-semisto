import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes, Option } from "./administratif";

// Les Subsides d'Administratif (GET /my/administration/subsidies), réservés à la
// lentille `administratio` : les subsides d'UNE structure (accordé, reçu, à
// recevoir, justifié, à justifier, l'échéance du rapport), la fiche du
// tiroir avec ses tranches (recettes) et ses dépenses justifiées, et les
// gestes de la v1 : créer, modifier, supprimer, une cellule, relier, détacher.

export type RapportSubside = { etat: "done" | "late" | "soon" | "later"; libelle: string };

export type LigneSubside = {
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
  report: RapportSubside | null;
};

export type ListeSubsides = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  sous_titre: string;
  en_cours: { granted_cents: number; received_cents: number; to_receive_cents: number };
  colonnes: Colonnes;
  lignes: LigneSubside[];
  totaux: { nombre: number; granted_cents: number; received_cents: number; to_receive_cents: number; justified_cents: number; to_justify_cents: number };
  options: { structures: { id: number; nom: string }[]; statuts: Option[]; poles: Option[] };
  vide: string | null;
  aide: string;
};

export type PieceSubside = {
  id: number;
  nom: string;
  reference: string;
  date: string;
  montant_cents: number;
  categorie: string | null;
  // Les tranches seulement.
  recue?: boolean;
  rubrique_subsides?: boolean;
};

export type SorteSubside = "installments" | "expenses";

export type FicheSubside = LigneSubside & {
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
  installments: PieceSubside[];
  expenses: PieceSubside[];
  candidats: Record<SorteSubside, PieceSubside[]>;
};

export function requeteSubsides(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/subsidies${q ? `?${q}` : ""}`;
}

export function useSubsides(params: URLSearchParams, actif: boolean) {
  const chemin = requeteSubsides(params);
  return useQuery<ListeSubsides>({
    queryKey: ["administratif", "subsides", chemin],
    queryFn: ({ signal }) => api<{ administratif_subsides: ListeSubsides }>(chemin, { signal }).then((r) => r.administratif_subsides),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useSubside(id: number | null) {
  return useQuery<FicheSubside>({
    queryKey: ["administratif", "subside", id],
    queryFn: ({ signal }) => api<{ subside: FicheSubside }>(`/my/administration/subsidies/${id}`, { signal }).then((r) => r.subside),
    enabled: id !== null,
  });
}

// Les champs du formulaire v1 ; le montant accordé part tel qu'on l'a tapé,
// le serveur le lit strictement (« 12,345 » est refusé, jamais arrondi).
export type SaisieSubside = {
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

type Reponse = { subside: FicheSubside; message: string };

export const creerSubside = (saisie: SaisieSubside) => api<Reponse>("/my/administration/subsidies", { method: "POST", body: saisie });
export const modifierSubside = (id: number, saisie: SaisieSubside) => api<Reponse>(`/my/administration/subsidies/${id}`, { method: "PATCH", body: saisie });
export const supprimerSubside = (id: number) => api<{ message: string }>(`/my/administration/subsidies/${id}`, { method: "DELETE" });

export const champSubside = (id: number, champ: string, valeur: string | string[]) =>
  api<{ ligne: LigneSubside }>(`/my/administration/subsidies/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.ligne);

export const relierPieces = (id: number, sorte: SorteSubside, ids: number[]) =>
  api<Reponse & { refus: { nom: string; messages: string[] }[] }>(`/my/administration/subsidies/${id}/records`, { method: "POST", body: { sorte, ids } });

export const detacherPiece = (id: number, sorte: SorteSubside, piece: number) =>
  api<Reponse>(`/my/administration/subsidies/${id}/records/${sorte}/${piece}`, { method: "DELETE" });
