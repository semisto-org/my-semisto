import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { ApiSessionHeader } from "./academyAttendances";
import { api } from "./client";

// L'onglet « Bilan » d'une session Academy (GET /my/academy/sessions/:id/finances,
// v1 `participant_lists/finances#show`) : lecture pure, depuis le rapport
// financier de la formation. Le seul geste est clôturer ou rouvrir le bilan
// (POST|DELETE /participant_lists/:id/finance_closing). La clôture renvoie les
// montants que la personne a lus (`figures`) : un bilan qui a bougé entre-temps
// est refusé en 409 `figures_changed`, rien n'est figé.

export type Figures = Record<string, number>;

export type Contribution = {
  kind: "pole" | "experience";
  status: "open" | "closed";
  closed_on: string | null;
  closed_by: string | null;
  net_cents: number;
  drift_cents: number;
  can_close: boolean;
  can_reopen: boolean;
  figures: Figures | null;
  pole?: { label: string; rate_percent: number; pole_rate_percent: number; common_pot_cents: number; pole_pot_cents: number };
  experience?: {
    rule: { effective_from: string; trainer_percent: number; pole_percent: number; project_percent: number } | null;
    pot_name: string | null;
    revenue_cents: number;
    reimbursed_cents: number;
    net_cents: number;
    trainer_cents: number;
    pole_cents: number;
    project_cents: number;
    invoice_cents: number;
    cancelled: boolean;
    uncovered_cents: number;
  };
};

export type PageFinances = {
  id: number;
  header: ApiSessionHeader;
  anything: boolean;
  summary: {
    collected_cents: number;
    pending_cents: number;
    other_revenue_cents: number;
    // Hors TVA, comme les dépenses : ce que compare le solde net. Le reste est TVA comprise.
    collected_excl_vat_cents: number;
    other_revenue_excl_vat_cents: number;
    vat_rate: number;
    expenses_cents: number;
    net_cents: number;
    expected_cents: number;
    outstanding_cents: number;
    discounts_cents: number;
  };
  contribution: Contribution | null;
  registrations: {
    id: number;
    name: string;
    url: string;
    status: string;
    status_label: string;
    category: string | null;
    packs: string[];
    expected_cents: number;
    paid_cents: number;
    last_paid_on: string | null;
    outstanding_cents: number;
  }[];
  revenues: { id: number; name: string; date: string | null; amount_cents: number }[];
  expenses: { id: number; name: string; date: string | null; category: string | null; amount_cents: number; total_excl_vat_cents: number | null }[];
  record_expense_url: string | null;
};

const key = (id: string | number) => ["academy", "session", String(id), "finances"];

export function useFinances(id: string | undefined) {
  return useQuery({
    queryKey: key(id ?? ""),
    queryFn: () => api<{ academy_session_finances: PageFinances }>(`/my/academy/sessions/${id}/finances`).then((r) => r.academy_session_finances),
    enabled: Boolean(id),
  });
}

// Après un geste, réussi ou refusé, le bilan se relit (et l'onglet, son solde).
export function useClosing(id: number) {
  const client = useQueryClient();
  const reread = () => client.invalidateQueries({ queryKey: ["academy", "session", String(id)] });
  return {
    close: useMutation({
      mutationFn: (figures: Figures) => api(`/participant_lists/${id}/finance_closing`, { method: "POST", body: { figures } }),
      onSettled: reread,
    }),
    reopen: useMutation({
      mutationFn: () => api(`/participant_lists/${id}/finance_closing`, { method: "DELETE" }),
      onSettled: reread,
    }),
  };
}
