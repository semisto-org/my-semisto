import { useQuery } from "@tanstack/react-query";
import type { RetardEcheancier } from "./academySession";
import { api } from "./client";

// L'accueil « Activités » de l'Academy (GET /my/academy/activities), réservé à
// la lentille `academio` (403 `insufficient_scope` sans elle). Les types suivent
// l'entrée OpenAPI de la même route. Les liens (`url`) mènent à l'écran v2 quand
// il existe, sinon à l'écran v1.

export type Onglet = { cle: string; libelle: string; url: string };

export type EtapeWorkflow = {
  etat: "a_lancer" | "en_cours" | "termine";
  phase: string | null;
  phase_libelle: string | null;
  prochaine: { titre: string; echeance: string | null } | null;
  a_traiter: number;
};

export type SessionAcademy = {
  id: number;
  nom: string;
  url: string;
  type: { id: number; nom: string } | null;
  couleur: string;
  du: string | null;
  au: string | null;
  statut: string | null;
  annulee: boolean;
  lieu: string | null;
  inscrits: number;
  capacite: number | null;
  workflow: EtapeWorkflow | null;
};

export type Seance = {
  id: number;
  session_id: number;
  session: string;
  type: string | null;
  url: string;
  couleur: string;
  du: string;
  au: string;
  debut: string;
  fin: string | null;
  journee: boolean;
  session_du: string | null;
  session_au: string | null;
  lieu: string | null;
  animateurs: string[];
  inscrits: number;
  capacite: number | null;
  workflow: EtapeWorkflow | null;
  conflits: string[];
};

export type Frise = {
  debut: string;
  fin: string;
  precedent: string;
  suivant: string;
  mois: string[];
  phases: { cle: string; libelle: string }[];
  lignes: { nom: string; url: string; couleur: string | null; seances: Seance[] }[];
  conges: { du: string; au: string; libelle: string | null }[];
};

export type EcheanceWorkflow = {
  id: number;
  titre: string;
  genre: string;
  genre_libelle: string;
  echeance: string | null;
  en_retard: boolean;
  statut: string;
  statut_libelle: string | null;
  session: string;
  url: string;
};

export type AccueilAcademy = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  actions: { ajouter_activite: string; ajouter_type: string };
  a_venir: SessionAcademy[];
  passees: SessionAcademy[];
  cette_semaine: { total: number; echeances: EcheanceWorkflow[] };
  frise: Frise;
  echeances_en_retard: InscriptionEnRetard[];
};

// Une inscription dont l'échéancier a une échéance en retard (toutes sessions confondues).
export type InscriptionEnRetard = {
  id: number;
  nom: string;
  session: string;
  couleur: string;
  url: string;
  retard: RetardEcheancier;
};

export function useAccueilAcademy(debut: string | null, enabled = true) {
  return useQuery({
    queryKey: ["academy", "activites", debut ?? "courant"],
    queryFn: ({ signal }) =>
      api<{ academy_activities: AccueilAcademy }>(`/my/academy/activities${debut ? `?debut=${encodeURIComponent(debut)}` : ""}`, { signal }).then(
        (r) => r.academy_activities,
      ),
    // Changer de période garde la page affichée le temps de lire la suivante.
    placeholderData: (precedent) => precedent,
    enabled,
  });
}
