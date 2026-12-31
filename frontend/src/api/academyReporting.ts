import { useQuery } from "@tanstack/react-query";
import type { Tab } from "./academy";
import { api } from "./client";

// L'onglet Reporting de l'Academy, en lecture : Finances
// (GET /my/academy/reporting/finances) et Remplissage
// (GET /my/academy/reporting/occupancy), réservés à la lentille `academio`
// (403 `insufficient_scope` sans elle). Les types suivent les entrées OpenAPI
// des mêmes routes. Les montants sont en centimes d'euro, les taux en fractions
// (0.5 = 50 %) ou null quand ils n'existent pas.

export type ActivityType = { id: number; nom: string; couleur: string | null };

export type RemainderRow = {
  id: number;
  nom: string;
  url: string;
  expected_cents: number;
  collected_cents: number;
  remainder_cents: number;
  overdue_cents: number;
  overdue_people: number;
};

export type SummaryType = {
  type: ActivityType | null;
  activites: number;
  revenues_cents: number;
  expenses_cents: number;
  balance_cents: number;
};

export type ActivitySummary = {
  id: number;
  nom: string;
  url: string;
  type: string | null;
  registrations_cents: number;
  pending_cents: number;
  other_revenues_cents: number;
  expenses_cents: number;
  balance_cents: number;
  shared_pot: { cents: number; cloture: boolean } | null;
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
  by_type: (Envelope & { type: ActivityType | null })[];
};

// `statut`, `attendu`, `remises`, `reste` et `en_attente` sont TVA comprise (ce que
// les personnes doivent et paient) ; recettes, dépenses et soldes sont hors TVA.
export type FinancesAcademy = {
  onglets: Tab[];
  sous_onglets: Tab[];
  statut: { collected_cents: number; expected_cents: number; overdue_cents: number; overdue_people: number };
  totaux: {
    revenues_cents: number;
    registrations_cents: number;
    expenses_cents: number;
    balance_cents: number;
    expected_cents: number;
    discounts_cents: number;
    remainder_to_collect_cents: number;
  };
  shared_pot: { paid_cents: number; closed_balances: number; estime_cents: number; open_balances: number };
  remainder_to_collect: RemainderRow[];
  money_moved: boolean;
  vide: boolean;
  by_type: SummaryType[];
  by_activity: ActivitySummary[];
  seasons: Season[];
  liens: { administratif_depenses: string };
};

export type FillRow = {
  id: number;
  nom: string;
  url: string;
  du: string | null;
  au: string | null;
  dates: string | null;
  lieu: string | null;
  annulee: boolean;
  inscrits: number;
  awaiting_deposit: number;
  places: number;
  remplissage: number | null;
  class_sessions: number;
  presence: number | null;
};

export type FillGroup = {
  type: ActivityType | null;
  activites: number;
  inscrits: number;
  places: number;
  remplissage: number | null;
  lignes: FillRow[];
};

export type AcademyFill = {
  onglets: Tab[];
  sous_onglets: Tab[];
  totaux: { activites: number; inscrits: number; remplissage: number | null; presence: number | null };
  groupes: FillGroup[];
  liens: { finances: string };
};

// Reporting › Canaux (GET /my/academy/reporting/channels): shares are fractions
// of the people who answered, null while nobody has.
export type ReferralChannelsPostponement = {
  onglets: Tab[];
  sous_onglets: Tab[];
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
      api<{ academy_channels: ReferralChannelsPostponement }>("/my/academy/reporting/channels", { signal }).then((r) => r.academy_channels),
    enabled,
  });
}

// Visitors and registrations by source, from Plausible
// (GET /my/academy/reporting/traffic_sources).
export type TrafficCount = { name: string; visitors: number; registrations: number };
export type TrafficSourcesPostponement = {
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
      api<{ academy_traffic_sources: TrafficSourcesPostponement }>("/my/academy/reporting/traffic_sources", { signal }).then((r) => r.academy_traffic_sources),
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

export function useAcademyFill(enabled = true) {
  return useQuery({
    queryKey: ["academy", "reporting", "remplissage"],
    queryFn: ({ signal }) =>
      api<{ academy_remplissage: AcademyFill }>("/my/academy/reporting/occupancy", { signal }).then((r) => r.academy_remplissage),
    enabled,
  });
}
