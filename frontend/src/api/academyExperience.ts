import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";

// Semisto Experience dans l'Academy : le calendrier des dates ouvertes aux
// formateur·rices (GET /my/academy/experience) et la page d'une date
// (GET /my/academy/experience/:id), réservés à la lentille `academio`. Les
// gestes passent par les routes de la lentille déjà là
// (`/academio/experience_slots`, `/academio/experience_proposals`). Les types
// suivent les entrées OpenAPI.

export type Choice = { id: number; name: string };

export type DateState = "open" | "deadline_passed" | "past" | "closed" | "assigned";

export type CalendarDate = {
  id: number;
  date: string;
  start: string;
  finish: string;
  state: DateState;
  state_label: string;
  theme: string | null;
  location: string | null;
  proposals: number;
  session: { name: string } | null;
  limit_date: string | null;
  url: string;
};

export type Calendar = {
  tabs: Tab[];
  subtabs: Tab[];
  panes: Tab[];
  year: number;
  years: number[];
  types: Choice[];
  locations: Choice[];
  links: { types: string };
  second_saturdays: boolean;
  template: { date: string | null; start: string; finish: string; type_id: number | null; venue_id: number | null };
  dates: CalendarDate[];
};

export type Proposal = {
  id: number;
  title: string;
  trainer: string;
  membership: { key: string; label: string };
  status: "submitted" | "selected" | "declined" | "withdrawn";
  status_label: string;
  digest: string;
  details: { label: string; text: string }[];
  minimum: number;
  maximum: number;
  price_cents: number;
  fees_cents: number;
  costs: { label: string; amount_cents: number }[];
  remuneration: string;
  billing_name: string;
  billing_number: string | null;
  contact: string;
  phone: string | null;
  agreement: string;
  minimum_reglable: boolean;
  retenable: boolean;
  declinable: boolean;
};

export type PageDate = {
  date: {
    id: number;
    date: string;
    start: string;
    finish: string;
    state: DateState;
    state_label: string;
    type_id: number;
    venue_id: number | null;
    theme: string;
    notes: string;
    limit_date: string | null;
    status: string;
    closable: boolean;
  };
  types: Choice[];
  locations: Choice[];
  session: { name: string; url: string } | null;
  retained_session: {
    proposal_id: number;
    title: string;
    cancelled_on: string | null;
    cancellable: boolean;
    registrants: number | null;
    minimum: number;
    under_minimum: boolean;
  } | null;
  proposals: Proposal[];
  deletable: boolean;
  links: { calendar: string };
};

// Ce que le formulaire d'une date écrit (`ExperienceSlot::EDITABLE_ATTRIBUTES`).
export type WrittenDate = {
  date: string;
  start_time: string;
  end_time: string;
  training_type_id: number | null;
  training_location_id: number | null;
  theme: string;
  proposals_deadline: string;
  notes: string;
  status?: "open" | "closed";
};

const KEY = ["academy", "experience"] as const;

export function useCalendar(year: number | null, enabled = true) {
  return useQuery({
    queryKey: [...KEY, "calendrier", year],
    queryFn: () => api<{ academy_experience: Calendar }>(`/my/academy/experience${year ? `?year=${year}` : ""}`).then((r) => r.academy_experience),
    placeholderData: keepPreviousData,
    enabled,
  });
}

export function usePageDate(id: number, enabled = true) {
  return useQuery({
    queryKey: [...KEY, "date", id],
    queryFn: () => api<{ academy_experience_date: PageDate }>(`/my/academy/experience/${id}`).then((r) => r.academy_experience_date),
    enabled,
  });
}

function useWriting<V, R = unknown>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    // Le calendrier, la date, et l'accueil (une session peut naître).
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

type RenderedDate = { experience_slot: { id: number; date: string } };

export const useOpenDate = () => useWriting<WrittenDate, RenderedDate>((d) => api("/academio/experience_slots", { method: "POST", body: d }));

export const useSecondSaturdays = () =>
  useWriting<{ year: number; template: Partial<WrittenDate> }, { experience_slots: { id: number }[] }>(({ year: year, template: template }) =>
    api(`/academio/experience_slots/second_saturdays?year=${year}`, { method: "POST", body: template }),
  );

export const useEditDate = (id: number) => useWriting<WrittenDate, RenderedDate>((d) => api(`/academio/experience_slots/${id}`, { method: "PATCH", body: d }));

export const useDeleteDate = (id: number) => {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/academio/experience_slots/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: [...KEY, "date", id] });
      return client.invalidateQueries({ queryKey: [...KEY, "calendrier"] });
    },
  });
};

export type ProposalAction = "select" | "decline" | "cancel";

export const useProposalAction = () =>
  useWriting<{ id: number; gesture: ProposalAction }>(({ id, gesture: action }) => api(`/academio/experience_proposals/${id}/${action}`, { method: "POST" }));

export const useMinimum = () =>
  useWriting<{ id: number; minimum: number }>(({ id, minimum }) =>
    api(`/academio/experience_proposals/${id}`, { method: "PATCH", body: { min_participants: minimum } }),
  );

// « 13 mars 2027 », « samedi 13 mars », « mars 2027 », sans fuseau : des jours calendaires.
function day(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1);
}
export const weekDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long" }).format(day(iso));
export const fullDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric" }).format(day(iso));
export const longDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(day(iso));
export const shortDay = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(day(iso));
export const month = (iso: string) => {
  const t = new Intl.DateTimeFormat("fr-BE", { month: "long", year: "numeric" }).format(day(iso));
  return t.charAt(0).toUpperCase() + t.slice(1);
};
export const euros = (cents: number) =>
  new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: cents % 100 === 0 ? 0 : 2 }).format(cents / 100);
