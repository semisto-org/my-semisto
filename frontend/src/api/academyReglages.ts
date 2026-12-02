import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";

// L'onglet « Réglages » d'une session Academy (GET /my/academy/sessions/:id/reglages,
// v1 `trainings#edit`). Garde de l'écran v1 : membre du projet, sans grant
// `academio`. Les écritures passent par les portes existantes :
// PATCH /projects/:id (nom, dates), PATCH /projects/:id/training (le reste),
// POST /projects/:id/training/apply_template et PATCH /projects/:id/training/trash.

export type ChampsReglages = {
  nom: string;
  du: string | null;
  au: string | null;
  training_type_id: number | null;
  training_location_id: number | null;
  academy_status: string;
  registration_mode: string;
  max_participants: number;
  requires_accommodation: boolean;
  share_participant_directory: boolean;
  documents_sent: boolean;
  expenses_received: boolean;
  facilitator_ids: number[];
  access_contact_ids: number[];
  checklist: string;
  coordinator_note: string;
  photo_album_url: string;
  activity_feedback: string;
};

export type Choix = { cle: string; libelle: string };
export type Personne = { id: number; nom: string };

export type PageReglages = {
  id: number;
  projet_id: number;
  entete: EnteteSessionApi;
  champs: ChampsReglages;
  types: Personne[];
  lieux: Personne[];
  statuts: Choix[];
  modes: Choix[];
  animateurs_proposables: Personne[];
  acces_proposables: Personne[];
  gabarit: boolean;
  checklist_progression: { faits: number; total: number };
  prix: { base_cents: number | null; acompte_cents: number | null; tva: number | null; autres_tarifs: number; packs: number; modifier: string };
  seances_url: string;
  suppression: { admin: boolean; inscrits: number; possible: boolean; jours: number };
};

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);
const cle = (id: string | undefined) => ["academy", "reglages", id] as const;

export function useReglages(id: string | undefined) {
  return useQuery({
    queryKey: cle(id),
    queryFn: ({ signal }) =>
      api<{ academy_session_reglages: PageReglages }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/reglages`, { signal }).then(
        (r) => r.academy_session_reglages,
      ),
    enabled: valide(id),
    retry: false,
  });
}

export type GesteReglages =
  | { geste: "session"; champs: { name?: string; starts_on?: string; ends_on?: string } }
  | { geste: "formation"; champs: Record<string, unknown> }
  | { geste: "gabarit" }
  | { geste: "supprimer" };

function appel(projetId: number, g: GesteReglages) {
  switch (g.geste) {
    case "session":
      return api(`/projects/${projetId}`, { method: "PATCH", body: g.champs });
    case "formation":
      return api(`/projects/${projetId}/training`, { method: "PATCH", body: g.champs });
    case "gabarit":
      return api<{ applied: boolean }>(`/projects/${projetId}/training/apply_template`, { method: "POST" });
    case "supprimer":
      return api(`/projects/${projetId}/training/trash`, { method: "PATCH" });
  }
}

// La relecture fait partie du geste : l'annonce et les champs portent sur
// l'état relu. Le nom et les dates s'affichent sur tous les onglets de la
// session : tout l'Academy se relit. Une session supprimée ne se relit pas.
export function useGesteReglages(projetId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteReglages) => appel(projetId, g) as Promise<unknown>,
    onSettled: (_d, _e, g) =>
      g.geste === "supprimer"
        ? client.invalidateQueries({ queryKey: ["academy"], refetchType: "none" })
        : client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
