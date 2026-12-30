import { useQuery } from "@tanstack/react-query";
import type { Choix, Personne } from "./academyReglages";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";

// L'onglet « Aperçu » d'une session Academy (GET /my/academy/sessions/:id/overview,
// v1 `/participant_lists/:id/overview`) : ce qui partira tout seul, la note du
// coordinateur, les séances et la fiche modifiable sur place. Garde de l'outil
// Formation (membre du projet, sans grant `academio`). Les écritures passent
// par les portes des Réglages (`useGesteReglages`).

export type SeanceApercu = {
  id: number;
  titre: string;
  lieu: string | null;
  point_rdv: string | null;
  annulee: boolean;
  logistique: boolean;
  debut: string;
  fin: string | null;
  journee: boolean;
  url: string;
};

export type FicheSession = {
  nom: string;
  du: string | null;
  au: string | null;
  type: { id: number; nom: string; couleur: string | null } | null;
  lieu: { id: number; nom: string } | null;
  places: number;
  mode: string;
  mode_libelle: string;
  statut: string;
  statut_libelle: string;
  formateurs: Personne[];
};

// One line of « Ce qu'il reste à faire pour cette étape »: the server says what, how many and where; the screen writes it.
export type RemainingKind =
  | "price" | "place" | "seance" | "opening" | "confirm_session" | "confirm_registrations" | "stale_registrations"
  | "late_payments" | "refunds" | "attendance" | "program" | "task" | "closing";
export type Remaining = {
  kind: RemainingKind;
  late: boolean;
  count: number | null;
  cents: number | null;
  date: string | null;
  title: string | null;
  people: string[];
  url: string;
};

export type PageApercu = {
  id: number;
  projet_id: number;
  lecture: boolean;
  entete: EnteteSessionApi;
  emails_auto: { prevus: { genre: string; libelle: string; date: string }[]; url: string };
  remaining: Remaining[];
  other_tasks: number;
  seats: { taken: number; capacity: number | null; free: number | null };
  money: { paid_cents: number; expected_cents: number };
  price: { cents: number; deposit_cents: number | null } | null;
  note: string;
  seances: SeanceApercu[];
  ajouter_seance: string | null;
  fiche: FicheSession;
  formulaire: { types: Personne[]; lieux: Personne[]; statuts: Choix[]; modes: Choix[]; formateurs_proposables: Personne[] } | null;
};

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function useApercu(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "apercu", id],
    queryFn: ({ signal }) =>
      api<{ academy_session_apercu: PageApercu }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/overview`, { signal }).then((r) => r.academy_session_apercu),
    enabled: valide(id),
    retry: false,
  });
}
