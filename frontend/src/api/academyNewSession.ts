import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Ajouter une activité » (GET et POST /my/academy/sessions/new), réservé à la
// lentille `academio` (403 `insufficient_scope` sans elle). La création passe
// par le service v1 `Academio::NewSession` ; un formulaire refusé revient en
// 422 `invalid` avec ses messages. Les types suivent l'entrée OpenAPI.

export type TypeCatalogue = { id: number; nom: string; couleur: string | null; description: string | null; etapes: number };

export type Day = { date: string | null; debut: string; fin: string };

export type SessionForm = {
  type_id: number;
  nom: string | null;
  journees: Day[];
  venue_id: number | null;
  facilitator_ids: number[];
  prix: string | null;
  acompte: string | null;
  tva: string | null;
  places: number | null;
  inscription: string;
  accommodation: boolean;
  launch_workflow: boolean;
  workflow_steps: number;
};

export type NewActivity = {
  types: TypeCatalogue[];
  formulaire: SessionForm | null;
  lieux: { id: number; nom: string; compatible: boolean }[];
  animateurs: { id: number; nom: string }[];
  registration_modes: { cle: string; libelle: string }[];
  liens: { new_type: string };
};

export type SessionToCreate = {
  training_type_id: number;
  name: string;
  training_location_id: number | null;
  price_euros: string;
  deposit_euros: string;
  vat_rate: string;
  max_participants: string;
  registration_mode: string;
  requires_accommodation: boolean;
  start_workflow: boolean;
  facilitator_ids: number[];
  days: { date: string; starts: string; ends: string }[];
};

export type CreatedSession = { id: number; session_id: number | null; url: string };

export function useNewActivity(type: number | null, enabled = true) {
  return useQuery({
    queryKey: ["academy", "nouvelle", type ?? "aucun"],
    queryFn: ({ signal }) =>
      api<{ academy_nouvelle: NewActivity }>(`/my/academy/sessions/new${type ? `?type=${type}` : ""}`, { signal }).then((r) => r.academy_nouvelle),
    // Changer de type garde la page affichée le temps de lire le gabarit suivant.
    placeholderData: (previous) => previous,
    enabled,
  });
}

export function useCreateSession() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (session: SessionToCreate) =>
      api<{ session: CreatedSession }>("/my/academy/sessions/new", { method: "POST", body: { session } }).then((r) => r.session),
    // L'accueil Activités et sa frise doivent montrer la nouvelle session.
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
