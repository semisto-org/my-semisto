import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";

// La lentille Finances (v2), en lecture, réservée au droit `financio` du hub.
// Les types suivent l'entrée OpenAPI de GET /my/finances/overview. Les montants
// arrivent formatés (comme la v1) : l'écran n'en recalcule aucun.

export type CalculLine = { op: string | null; label: string; value: string | null; url: string | null; hint: string | null };

// « D'où vient ce chiffre ? » : le détail d'un montant calculé.
export type Calcul = {
  title: string;
  open_label: string;
  lines: CalculLine[];
  more: number;
  more_text: string | null;
  hover_count: number;
  hover_more_text: string | null;
  result: CalculLine | null;
  note: string | null;
  links: { label: string; url: string }[];
  click_hint: string;
};

export type FinancesFrame = {
  structure_id: string;
  structure_name: string;
  structures: { id: string; name: string; empty: boolean }[];
  empty: boolean;
  freshness: { state: "empty" | "stale" | "fresh" | "unknown"; title?: string; text?: string };
  nav: { key: string; label: string; url: string; current: boolean }[];
  ask_url: string | null;
};

type Kpi = { label: string; value: string; sub: string | null; calcul: Calcul | null };

export type Verdict = "ok" | "watch" | "tight" | "unknown";

export type FinancesOverview = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  verdict?: { key: Verdict; title: string; chip: string; text: string; consolidated: string | null };
  kpis?: {
    available: Kpi;
    autonomy: Kpi & { gauge: { fill: number; mark: number; verdict: Verdict } | null };
    result: Kpi & { negative: boolean };
    outstanding: {
      label: string;
      to_collect: { label: string; value: string; calcul: Calcul };
      to_pay: { label: string; value: string; calcul: Calcul };
      late: boolean;
      late_text: string;
    };
  };
  chart?: {
    width: number;
    height: number;
    line: string | null;
    area: string | null;
    projection: string | null;
    projection_x: number;
    threshold_y: number | null;
    zero_y: number;
    labels: { x: number; label: string; projected: boolean }[];
    now: { x: number; y: number } | null;
    title: string;
    real: string;
    projected: string;
    threshold: string | null;
    aria: string;
  };
  moves?: { title: string; items: { amount: string; positive: boolean; label: string }[]; empty: string; more: string; more_url: string };
  bars?: { title: string; revenues: string; expenses: string; items: { month: string; revenues_px: number; expenses_px: number; tip: string }[] };
  trust?: { title: string; method: string; method_url: string; items: { value: string; label: string }[] };
};

export function useFinancesOverview(structureId: string | null, enabled: boolean) {
  const query = structureId ? `?${new URLSearchParams({ structure_id: structureId })}` : "";
  return useQuery<FinancesOverview>({
    queryKey: ["finances", "overview", structureId],
    queryFn: ({ signal }) => api<{ finances_overview: FinancesOverview }>(`/my/finances/overview${query}`, { signal }).then((r) => r.finances_overview),
    enabled,
    placeholderData: keepPreviousData,
  });
}
