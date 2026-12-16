import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { Personne } from "./academyReglages";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";

// Une séance d'une session Academy, à ajouter ou à modifier
// (GET /my/academy/sessions/:id/seances/new et …/seances/:seanceId), d'après le
// composer v1 sur un projet Academy. Garde de l'onglet « Aperçu ». Les écritures
// passent par les portes existantes : POST /recordings/:calendrier/schedule_entries,
// PATCH et DELETE /recordings/:id/schedule_entry, POST et DELETE /recordings/:id/cancel.

export type ChampsSeance = {
  titre: string;
  debut_date: string | null;
  debut_heure: string | null;
  fin_date: string | null;
  fin_heure: string | null;
  journee: boolean;
  point_rdv: string;
  // Le déroulé de la journée, heure par heure (texte riche).
  deroule: string;
  deroule_editable?: boolean;
  hebergement: string;
  // Le serveur dit si l'éditeur sait relire le texte (vidéo, cadre intégré, pièces jointes gardés) ; absent, l'écran en juge.
  hebergement_editable?: boolean;
  repas: string;
  repas_editable?: boolean;
  a_emporter: string;
  animateurs: number[];
};

export type PageSeance = {
  id: number | null;
  session_id: number;
  projet_id: number;
  lecture: boolean;
  calendrier_id: number;
  entete: EnteteSessionApi;
  retour: string;
  liens: { plus_options: string; fiche: string | null };
  champs: ChampsSeance;
  serie: boolean;
  regle: boolean;
  annulation: { annulee: boolean; motif: string | null; possible: boolean; retablir: boolean } | null;
  animateurs_proposables: Personne[];
};

export type Portee = "this" | "following" | "all";

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function useSeance(sessionId: string | undefined, seanceId: string | undefined) {
  const nouvelle = seanceId === undefined;
  return useQuery({
    queryKey: ["academy", "seance", sessionId, seanceId ?? "new"],
    queryFn: ({ signal }) =>
      api<{ academy_seance: PageSeance }>(
        `/my/academy/sessions/${encodeURIComponent(sessionId ?? "")}/seances/${nouvelle ? "new" : encodeURIComponent(seanceId)}`,
        { signal },
      ).then((r) => r.academy_seance),
    enabled: valide(sessionId) && (nouvelle || valide(seanceId)),
    retry: false,
  });
}

export type GesteSeance =
  | { geste: "ajouter"; calendrier: number; champs: Record<string, unknown> }
  | { geste: "modifier"; id: number; champs: Record<string, unknown>; portee?: Portee }
  | { geste: "annuler"; id: number; motif: string }
  | { geste: "retablir"; id: number }
  | { geste: "supprimer"; id: number; portee?: Portee };

function appel(g: GesteSeance) {
  switch (g.geste) {
    case "ajouter":
      return api(`/recordings/${g.calendrier}/schedule_entries`, { method: "POST", body: { schedule_entry: g.champs } });
    case "modifier":
      return api(`/recordings/${g.id}/schedule_entry`, {
        method: "PATCH",
        body: { schedule_entry: g.champs, ...(g.portee ? { recurring_scope: g.portee } : {}) },
      });
    case "annuler":
      return api(`/recordings/${g.id}/cancel`, { method: "POST", body: { reason: g.motif } });
    case "retablir":
      return api(`/recordings/${g.id}/cancel`, { method: "DELETE" });
    case "supprimer":
      return api(`/recordings/${g.id}/schedule_entry${g.portee ? `?recurring_scope=${g.portee}` : ""}`, { method: "DELETE" });
  }
}

// La séance et l'Aperçu se relisent après chaque geste. Une séance supprimée
// ne se relit pas (elle sortirait en 404 sous les yeux de la personne).
export function useGesteSeance() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteSeance) => appel(g) as Promise<unknown>,
    onSettled: (_d, _e, g) =>
      client.invalidateQueries({ queryKey: ["academy"], refetchType: g.geste === "supprimer" ? "none" : "active" }),
  });
}
