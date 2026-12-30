import { useQuery } from "@tanstack/react-query";
import type { Onglet } from "./academy";
import { api } from "./client";

// L'onglet Reporting de l'Academy, en lecture : Finances
// (GET /my/academy/reporting/finances) et Remplissage
// (GET /my/academy/reporting/occupancy), réservés à la lentille `academio`
// (403 `insufficient_scope` sans elle). Les types suivent les entrées OpenAPI
// des mêmes routes. Les montants sont en centimes d'euro, les taux en fractions
// (0.5 = 50 %) ou null quand ils n'existent pas.

export type TypeActivite = { id: number; nom: string; couleur: string | null };

export type LigneReste = {
  id: number;
  nom: string;
  url: string;
  attendu_cents: number;
  encaisse_cents: number;
  reste_cents: number;
  en_retard_cents: number;
  en_retard_personnes: number;
};

export type BilanType = {
  type: TypeActivite | null;
  activites: number;
  recettes_cents: number;
  depenses_cents: number;
  solde_cents: number;
};

export type BilanActivite = {
  id: number;
  nom: string;
  url: string;
  type: string | null;
  inscriptions_cents: number;
  en_attente_cents: number;
  autres_recettes_cents: number;
  depenses_cents: number;
  solde_cents: number;
  pot_commun: { cents: number; cloture: boolean } | null;
  season: number | null;
  finished: boolean;
  shared_cents: number;
  available_cents: number;
};

// What a season (September to August) leaves to pay a coordinator, excl. VAT.
export type Envelope = { activities: number; revenue_cents: number; expenses_cents: number; shared_cents: number; available_cents: number };
export type Season = {
  year: number | null;
  label: string | null;
  over: boolean;
  default: boolean;
  finished: Envelope;
  upcoming: Envelope;
  by_type: (Envelope & { type: TypeActivite | null })[];
};

// `statut`, `attendu`, `remises`, `reste` et `en_attente` sont TVA comprise (ce que
// les personnes doivent et paient) ; recettes, dépenses et soldes sont hors TVA.
export type FinancesAcademy = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  statut: { encaisse_cents: number; attendu_cents: number; en_retard_cents: number; en_retard_personnes: number };
  totaux: {
    recettes_cents: number;
    inscriptions_cents: number;
    depenses_cents: number;
    solde_cents: number;
    attendu_cents: number;
    remises_cents: number;
    reste_a_encaisser_cents: number;
  };
  pot_commun: { verse_cents: number; bilans_clotures: number; estime_cents: number; bilans_ouverts: number };
  reste_a_encaisser: LigneReste[];
  argent_a_circule: boolean;
  vide: boolean;
  par_type: BilanType[];
  par_activite: BilanActivite[];
  seasons: Season[];
  liens: { administratif_depenses: string };
};

export type LigneRemplissage = {
  id: number;
  nom: string;
  url: string;
  du: string | null;
  au: string | null;
  dates: string | null;
  lieu: string | null;
  annulee: boolean;
  inscrits: number;
  en_attente_acompte: number;
  places: number;
  remplissage: number | null;
  seances: number;
  presence: number | null;
};

export type GroupeRemplissage = {
  type: TypeActivite | null;
  activites: number;
  inscrits: number;
  places: number;
  remplissage: number | null;
  lignes: LigneRemplissage[];
};

export type RemplissageAcademy = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  totaux: { activites: number; inscrits: number; remplissage: number | null; presence: number | null };
  groupes: GroupeRemplissage[];
  liens: { finances: string };
};

// Reporting › Canaux (GET /my/academy/reporting/channels): shares are fractions
// of the people who answered, null while nobody has.
export type ReferralChannelsReport = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  question: string;
  asked: number;
  answered: number;
  unanswered: number;
  channels: { key: string; label: string; count: number; share: number | null }[];
  others: { text: string; count: number }[];
};

export function useReferralChannels(enabled = true) {
  return useQuery({
    queryKey: ["academy", "reporting", "channels"],
    queryFn: ({ signal }) =>
      api<{ academy_channels: ReferralChannelsReport }>("/my/academy/reporting/channels", { signal }).then((r) => r.academy_channels),
    enabled,
  });
}

// Visitors and registrations by source, from Plausible
// (GET /my/academy/reporting/traffic_sources).
export type TrafficCount = { name: string; visitors: number; registrations: number };
export type TrafficSourcesReport = {
  configured: boolean;
  since: string;
  online_registrations: number;
  sources: (TrafficCount & { campaigns: TrafficCount[] })[];
  payment_return_registrations: number;
  error: "unavailable" | null;
};

export function useTrafficSources() {
  return useQuery({
    queryKey: ["academy", "reporting", "traffic-sources"],
    queryFn: ({ signal }) =>
      api<{ academy_traffic_sources: TrafficSourcesReport }>("/my/academy/reporting/traffic_sources", { signal }).then((r) => r.academy_traffic_sources),
    retry: false,
    staleTime: 5 * 60 * 1000,
  });
}

export function useFinancesAcademy(enabled = true) {
  return useQuery({
    queryKey: ["academy", "reporting", "finances"],
    queryFn: ({ signal }) => api<{ academy_finances: FinancesAcademy }>("/my/academy/reporting/finances", { signal }).then((r) => r.academy_finances),
    enabled,
  });
}

export function useRemplissageAcademy(enabled = true) {
  return useQuery({
    queryKey: ["academy", "reporting", "remplissage"],
    queryFn: ({ signal }) =>
      api<{ academy_remplissage: RemplissageAcademy }>("/my/academy/reporting/occupancy", { signal }).then((r) => r.academy_remplissage),
    enabled,
  });
}
