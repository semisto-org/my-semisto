import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";

// The figures of the CRM (lot 4, 2026-12-24): GET /my/contact-requests/dashboard.

export type DashboardCounts = {
  received: number;
  won: number;
  lost: number;
  dropped: number;
  open: number;
};
export type DashboardFigures = DashboardCounts & {
  won_rate: number | null;
  median_days_to_first_contact: number | null;
  waiting_first_contact: number;
};
export type ContactDashboard = {
  year: number;
  years: number[];
  poles: { id: number; key: string | null; label: string }[];
  totals: DashboardFigures & { amount_won_cents: number };
  months: (DashboardCounts & { month: string })[];
  by_pole: (DashboardFigures & {
    pole: { id: number; key: string | null; label: string } | null;
  })[];
  origins: { value: string; label: string; count: number }[];
  loss_reasons: { reason: string; count: number }[];
};

export const useContactDashboard = (
  params: URLSearchParams,
  enabled = true,
) => {
  const query = params.toString();
  return useQuery<ContactDashboard>({
    queryKey: ["contacts", "dashboard", query],
    enabled,
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) =>
      api<{ contact_dashboard: ContactDashboard }>(
        `/my/contact-requests/dashboard${query ? `?${query}` : ""}`,
        { signal },
      ).then((r) => r.contact_dashboard),
  });
};
