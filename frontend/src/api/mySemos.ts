import { useInfiniteQuery, useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/semos/wallet et son relevé (app/models/mes_semos.rb) : « Mes
// Semos » comme l'écran My Semisto, en lecture. Le portefeuille est global
// (domicilié dans un hub) : aucun X-Hub-Id. Montants en centi-Semos.

export type HistoriqueReconnu = {
  cutoff_on: string;
  hours_cents: number;
  total_cents: number;
  granted_cents: number;
  left_cents: number;
  spread_months: number;
  spread_text: string;
  months_elapsed: number;
  next_on: string | null;
  next_cents: number;
};

export type Portefeuille = {
  status: "active" | "frozen";
  balance_cents: number;
  floor_cents: number;
  pending_hours_cents: number;
  held_hours_cents: number;
  pending_client_share_cents: number;
  next_demurrage: { on: string; amount_cents: number } | null;
  historique_reconnu: HistoriqueReconnu | null;
  nouvelle_charte: number | null;
};

export type MesSemos = {
  etat: "portefeuille" | "activation" | "pas_ouvert";
  aujourdhui: string;
  portefeuille: Portefeuille | null;
  activation: { charter_version: number; initial_credit_cents: number | null } | null;
};

export type LigneSemos = {
  id: number;
  occurred_on: string;
  kind: string;
  label: string;
  detail: string | null;
  amount_cents: number;
  balance_after_cents: number;
};

export type PageReleve = { lignes: LigneSemos[]; total: number; limit: number; offset: number };

// La v1 affiche tout le relevé d'un coup ; on charge par pages du maximum
// permis (200), « Voir plus » au-delà.
export const PAGE_RELEVE = 200;

const base = ["my-semos"] as const;

export function useMesSemos(enabled = true) {
  return useQuery<MesSemos>({
    enabled,
    queryKey: [...base, "portefeuille"],
    queryFn: ({ signal }) => api<{ my_semos: MesSemos }>("/my/semos/wallet", { signal }).then((r) => r.my_semos),
  });
}

export function useReleve(actif: boolean) {
  return useInfiniteQuery<PageReleve>({
    queryKey: [...base, "releve"],
    enabled: actif,
    initialPageParam: 0,
    queryFn: ({ signal, pageParam }) =>
      api<{ my_semos_entries: PageReleve }>(`/my/semos/wallet/entries?limit=${PAGE_RELEVE}&offset=${pageParam as number}`, { signal }).then(
        (r) => r.my_semos_entries,
      ),
    getNextPageParam: (derniere) => (derniere.lignes.length > 0 && derniere.offset + derniere.lignes.length < derniere.total ? derniere.offset + derniere.lignes.length : undefined),
  });
}
