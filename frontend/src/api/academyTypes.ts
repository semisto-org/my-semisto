import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// Les « Types d'activité » de l'Academy : le catalogue (GET /my/academy/types),
// la fiche d'un type (GET /my/academy/types/:id) et son workflow en lecture
// (GET /my/academy/types/:id/workflow), réservés à la lentille `academio`
// (403 `insufficient_scope` sans elle). Les écritures passent par les routes
// existantes : PATCH et DELETE /academio/types/:id. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type PrixBase = { libelle: string; prix_cents: number | null; acompte_cents: number | null };

export type TypeDuCatalogue = {
  id: number;
  nom: string;
  couleur: string;
  couleur_nom: string;
  description: string;
  resume: string;
  prix_base: PrixBase | null;
  etapes: number;
  a_venir: number;
  url: string;
  url_workflow: string;
  url_activite: string;
};

export type Catalogue = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  actions: { ajouter_type: string };
  types: TypeDuCatalogue[];
};

export type Tarif = { libelle: string; prix_cents: number | null; acompte_cents: number | null; places: number | null };
export type Pack = { nom: string; prix_cents: number | null; acompte_cents: number | null };

export type ModeleCouts = {
  renseigne: boolean;
  participants: number | null;
  marge_pourcent: number;
  cout_total_cents: number | null;
  cout_par_place_cents: number | null;
  prix_conseille_cents: number | null;
  prix_pratique_cents: number | null;
  seuil_participants: number | null;
};

export type FicheType = {
  id: number;
  nom: string;
  description: string;
  notes: string;
  site_web: string;
  question: { texte: string; obligatoire: boolean };
  experience: boolean;
  couleur: string;
  couleurs: { hex: string; nom: string }[];
  tarifs: Tarif[];
  packs: Pack[];
  formateurs: number[];
  formateurs_proposables: { id: number; nom: string }[];
  emails: { cle: string; libelle: string; actif: boolean }[];
  modele_couts: ModeleCouts;
  sessions_rattachees: number;
  etapes: number;
  liens: { catalogue: string; workflow: string; activite: string; modele_couts: string; edition_v1: string };
};

export type ActionWorkflow = { id: number; genre: "task" | "email" | "event"; genre_libelle: string; titre: string };
export type EtapeType = { id: number; titre: string; moment: string; moment_phrase: string; url_v1: string; actions: ActionWorkflow[] };
export type DejaEnPlace = { cle: string; libelle: string; moment: string; texte: string; actif: boolean; remplace: boolean };
export type PhaseWorkflow = { cle: string; libelle: string; indice: string; etapes: EtapeType[]; deja_en_place: DejaEnPlace[] };

export type WorkflowDuType = {
  type: { id: number; nom: string; couleur: string; url: string; url_activite: string };
  url_v1: string;
  phases: PhaseWorkflow[];
};

// Ce que PATCH /academio/types/:id accepte (TrainingType::EDITABLE_ATTRIBUTES).
// Tarifs et packs voyagent en lignes « libellé | prix | acompte | places »,
// comme le formulaire v1 : le modèle les relit avec le même analyseur.
export type ModificationType = {
  name: string;
  description: string;
  notes?: string;
  website_url: string;
  registration_question: string;
  registration_question_required: boolean;
  experience: boolean;
  color: string;
  default_categories: string;
  default_packs: string;
  trainer_ids: number[];
  email_settings: Record<string, boolean>;
};

export const cleCatalogue = ["academy", "types"] as const;
export const cleFiche = (id: number) => ["academy", "types", id] as const;
export const cleWorkflow = (id: number) => ["academy", "types", id, "workflow"] as const;

export function useCatalogue(enabled = true) {
  return useQuery({
    queryKey: cleCatalogue,
    queryFn: ({ signal }) => api<{ academy_types: Catalogue }>("/my/academy/types", { signal }).then((r) => r.academy_types),
    enabled,
  });
}

export function useFicheType(id: number, enabled = true) {
  return useQuery({
    queryKey: cleFiche(id),
    queryFn: ({ signal }) => api<{ academy_type: FicheType }>(`/my/academy/types/${id}`, { signal }).then((r) => r.academy_type),
    enabled,
  });
}

export function useWorkflowType(id: number, enabled = true) {
  return useQuery({
    queryKey: cleWorkflow(id),
    queryFn: ({ signal }) => api<{ academy_workflow: WorkflowDuType }>(`/my/academy/types/${id}/workflow`, { signal }).then((r) => r.academy_workflow),
    enabled,
  });
}

export function useModifierType(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: ModificationType) => api(`/academio/types/${id}`, { method: "PATCH", body: corps }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

export function useSupprimerType(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/academio/types/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: cleFiche(id) });
      return client.invalidateQueries({ queryKey: ["academy"] });
    },
  });
}

// « 1 450 € », « 95,50 € ».
export function euros(cents: number | null | undefined): string | null {
  if (cents === null || cents === undefined) return null;
  return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: cents % 100 === 0 ? 0 : 2 }).format(cents / 100);
}

// Le montant tel qu'on le retape dans un champ : « 95 », « 80,5 ».
export const montantSaisi = (cents: number | null | undefined) => (cents === null || cents === undefined ? "" : String(cents / 100).replace(".", ","));

// Une cellule de ligne : sans « | » (le séparateur) ni retour à la ligne.
const cellule = (texte: string) => texte.replace(/[|\r\n]+/g, " ").replace(/\s+/g, " ").trim();

export const lignesTarifs = (tarifs: { libelle: string; prix: string; acompte: string; places: string }[]) =>
  tarifs
    .filter((t) => t.libelle.trim())
    .map((t) => [t.libelle, t.prix, t.acompte, t.places].map(cellule).join(" | "))
    .join("\n");

export const lignesPacks = (packs: { nom: string; prix: string; acompte: string }[]) =>
  packs
    .filter((p) => p.nom.trim())
    .map((p) => [p.nom, p.prix, p.acompte].map(cellule).join(" | "))
    .join("\n");
