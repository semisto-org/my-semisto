import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";
import type { Calculation, CalculationFields } from "./academyPrice";

// « Idées » (GET /my/academy/ideas) et « Réglages › Codes promo »
// (GET /my/academy/promo-codes) de l'Academy, réservés à la lentille
// `academio` (403 `insufficient_scope` sans elle). Les types suivent les
// entrées OpenAPI des mêmes routes. Les gestes sur une idée passent par
// `/academio/ideas`.

export type Question = "venue" | "period" | "audience" | "takeaways" | "program" | "facilitators" | "price";
export type Stage = "reserve" | "in_progress" | "launched" | "set_aside";
export type Theme = { key: string; label: string };
export type Owner = { id: number; name: string; first_name: string };
export type IdeaSession = { id: number; name: string; starts_on: string | null; url: string };

// One line of the page: `answered` out of seven, and the question that comes next.
export type Idea = {
  id: number;
  title: string;
  url: string;
  preview: string | null;
  theme: string | null;
  type: string | null;
  owner: Owner | null;
  answered: number;
  next_question: Question | null;
  // Answers to its interest test, null when it has none.
  interested: number | null;
};

export type Ideas = {
  tabs: Tab[];
  total: number;
  max_in_progress: number;
  filters: { q: string; theme: string | null };
  words: string[];
  themes: (Theme & { count: number })[];
  reserve_total: number;
  sorting: { duplicates: number; without_theme: number; set_aside: number };
  in_progress: Idea[];
  reserve: Idea[];
  launched: (Idea & { sessions: IdeaSession[] })[];
};

export type IdeaToSort = { id: number; title: string; url: string; preview: string | null; answered: number; stage: Stage; tags: string[]; created_at: string };
export type IdeasSorting = { tabs: Tab[]; themes: Theme[]; duplicates: { ideas: IdeaToSort[] }[]; without_theme: IdeaToSort[]; set_aside: IdeaToSort[] };

export type Moment = { day: number; starts: string | null; ends: string | null; title: string; note: string | null };
export type Named = { id: number; name: string };
export type IdeaVenue = Named & { town: string | null; suits: boolean; sessions: number; suggested: boolean };

// The card of one idea: its answers, the lists to answer from, and what a session
// created now would take from it and from its type. A rich text comes sanitized, with
// its files (`…_source_html`) when the editor can read it back (`…_editable`).
export type IdeaCard = {
  tabs: Tab[];
  return_to: string;
  idea: {
    id: number;
    title: string;
    stage: Stage;
    theme: string | null;
    tags: string[];
    duration_days: number;
    max_participants: number | null;
    type: Named | null;
    owner: Owner | null;
    answered: Question[];
    missing: Question[];
    venue: (Named & { town: string | null }) | null;
    period: string;
    program: Moment[];
    facilitators: Named[];
    facilitators_note: string;
    price: { price_cents: number; practiced: boolean; participants: number | null; break_even: number | null; net_cents: number | null } | null;
    audience: string;
    audience_editable: boolean;
    audience_source_html: string | null;
    takeaways: string;
    takeaways_editable: boolean;
    takeaways_source_html: string | null;
    notes: string;
    notes_editable: boolean;
    notes_source_html: string | null;
  };
  sessions: IdeaSession[];
  interest: { total: number; open: boolean; to_notify: number; preferred_period: string | null } | null;
  calculation: Calculation;
  choices: { themes: Theme[]; types: (Named & { color: string | null })[]; people: Named[]; facilitators: Named[]; venues: IdeaVenue[] };
  session_preview: {
    facilitators: string[];
    facilitators_from_type: boolean;
    places: number | null;
    price_euros: string | null;
    price_from_type: boolean;
    vat_rate: string | null;
    workflow_steps: number;
    public_text: boolean;
  };
};

// The interest test of an idea: what the public page asks, and what the answers say.
export type PriceAnswer = "yes" | "too_expensive" | "unsure";
export type InterestTest = {
  question: string;
  intro: string;
  periods: string[];
  price_cents: number | null;
  open: boolean;
  url: string;
  total: number;
  since: string;
  to_notify: number;
  period_counts: { label: string; count: number; yes: number }[];
  price_counts: Record<PriceAnswer, number>;
  comments: { id: number; text: string; first_name: string | null }[];
};
export type IdeaInterest = {
  tabs: Tab[];
  idea: { id: number; title: string; period: string; break_even: number | null };
  test: InterestTest | null;
  suggestion: Pick<InterestTest, "question" | "intro" | "periods" | "price_cents">;
};
export type InterestWriting = Partial<Pick<InterestTest, "question" | "intro" | "periods" | "price_cents" | "open">>;

export type PromoCode = {
  id: number;
  code: string;
  reduction: string;
  state: "valid" | "inactive" | "upcoming" | "expired" | "exhausted";
  state_label: string;
  activities: string[];
  label: string | null;
  validite: string | null;
  uses: number;
  uses_label: string;
  edit: string;
};

export type PromoCodes = { tabs: Tab[]; subtabs: Tab[]; actions: { new_item: string }; codes: PromoCode[] };

export function useIdeas(params: URLSearchParams, enabled = true) {
  const query = params.toString();
  return useQuery<Ideas>({
    queryKey: ["academy", "ideas", query],
    queryFn: ({ signal }) => api<{ academy_ideas: Ideas }>(`/my/academy/ideas${query ? `?${query}` : ""}`, { signal }).then((r) => r.academy_ideas),
    // Searching or filtering keeps the page on screen while the next one is read.
    placeholderData: keepPreviousData,
    enabled,
  });
}

export function useIdeasSorting(enabled = true) {
  return useQuery<IdeasSorting>({
    queryKey: ["academy", "ideas", "sorting"],
    queryFn: ({ signal }) => api<{ academy_ideas_sorting: IdeasSorting }>("/my/academy/ideas/sorting", { signal }).then((r) => r.academy_ideas_sorting),
    enabled,
  });
}

export function usePromoCodes(enabled = true) {
  return useQuery<PromoCodes>({
    queryKey: ["academy", "codes-promo"],
    queryFn: ({ signal }) => api<{ academy_promo_codes: PromoCodes }>("/my/academy/promo-codes", { signal }).then((r) => r.academy_promo_codes),
    enabled,
  });
}

const ideaKey = (id: number) => ["academy", "idea", id] as const;

export function useIdeaCard(id: number, enabled = true) {
  return useQuery({
    queryKey: ideaKey(id),
    queryFn: ({ signal }) => api<{ academy_idea: IdeaCard }>(`/my/academy/ideas/${id}`, { signal }).then((r) => r.academy_idea),
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

export function useIdeaInterest(id: number, enabled = true) {
  return useQuery({
    queryKey: [...ideaKey(id), "interest"],
    queryFn: ({ signal }) => api<{ academy_idea_interest: IdeaInterest }>(`/my/academy/ideas/${id}/interest`, { signal }).then((r) => r.academy_idea_interest),
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

export function useWriteInterest(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: InterestWriting) => api<{ interest_test: InterestTest }>(`/academio/ideas/${id}/interest_test`, { method: "PUT", body }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

// What POST and PATCH /academio/ideas accept: only the keys sent are written.
export type IdeaWriting = Partial<{
  title: string;
  notes: string;
  tags: string[];
  stage: Stage;
  theme: string;
  period: string;
  audience: string;
  takeaways: string;
  program: Moment[];
  duration_days: number;
  facilitator_ids: number[];
  facilitators_note: string;
  owner_id: number | null;
  training_type_id: number | null;
  training_location_id: number | null;
  max_participants: number | null;
  price_estimate: CalculationFields;
}>;

// Every gesture on an idea. The screens are read again before the gesture ends, so
// that what follows it (the next question, the focus) finds the new state.
export type IdeaGesture =
  | { gesture: "note"; title: string }
  | { gesture: "write"; id: number; body: IdeaWriting }
  | { gesture: "start"; id: number; instead_of?: number }
  | { gesture: "merge"; id: number; idea_ids: number[] }
  | { gesture: "delete"; id: number };

export function useIdeaGesture() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: IdeaGesture): Promise<{ idea: { id: number; title: string } } | void> => {
      switch (g.gesture) {
        case "note":
          return api("/academio/ideas", { method: "POST", body: { title: g.title } });
        case "write":
          return api(`/academio/ideas/${g.id}`, { method: "PATCH", body: g.body });
        case "start":
          return api(`/academio/ideas/${g.id}/start`, { method: "POST", body: g.instead_of ? { instead_of: g.instead_of } : {} });
        case "merge":
          return api(`/academio/ideas/${g.id}/merge`, { method: "POST", body: { idea_ids: g.idea_ids } });
        case "delete":
          return api(`/academio/ideas/${g.id}`, { method: "DELETE" });
      }
    },
    onSuccess: (_, g) => {
      if (g.gesture === "delete") {
        client.removeQueries({ queryKey: ideaKey(g.id) });
        return client.invalidateQueries({ queryKey: ["academy", "ideas"] });
      }
      return client.invalidateQueries({ queryKey: ["academy"] });
    },
  });
}

export function useCreateIdeaSession(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: { days: { date: string; starts: string; ends: string }[]; start_workflow: boolean; announce?: boolean }) =>
      api<{ session: { id: number; session_id: number | null; url: string } }>(`/academio/ideas/${id}/sessions`, { method: "POST", body }).then((r) => r.session),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

// Le formulaire d'un code promo (GET /my/academy/promo-codes/new ou /:id).
export type PromoCodeRecord = {
  tabs: Tab[];
  subtabs: Tab[];
  return_to: string;
  uses: number;
  offerable_activities: { id: number; name: string }[];
  code: {
    id: number;
    code: string;
    label: string;
    kind: "percent" | "amount" | "price";
    percentage: string;
    removed_amount: string;
    target_price: string;
    from: string;
    until: string;
    max_uses: string;
    active: boolean;
    activities: number[];
    deletable: boolean;
  } | null;
};

export const codeRecordKey = (id: number | null) => ["academy", "code-promo", id ?? "new"] as const;

export function usePromoCodeRecord(id: number | null, enabled = true) {
  return useQuery({
    queryKey: codeRecordKey(id),
    queryFn: ({ signal }) => api<{ academy_promo_code: PromoCodeRecord }>(`/my/academy/promo-codes/${id ?? "new"}`, { signal }).then((r) => r.academy_promo_code),
    enabled: enabled && (id === null || (Number.isInteger(id) && id > 0)),
  });
}

// Ce que POST et PATCH /academio/promo_codes acceptent (PromoCode::EDITABLE_ATTRIBUTES) ;
// `amount_euros` porte le montant retiré (genre `amount`) ou le prix final (genre `price`).
export type PromoCodeWriting = {
  code: string;
  label: string;
  discount_kind: "percent" | "amount" | "price";
  percent_off: string;
  amount_euros: string;
  starts_on: string;
  ends_on: string;
  max_uses: string;
  active: boolean;
  activity_ids: number[];
};

export function useSavePromoCode(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: PromoCodeWriting) =>
      api<{ promo_code: { id: number } }>(id === null ? "/academio/promo_codes" : `/academio/promo_codes/${id}`, { method: id === null ? "POST" : "PATCH", body: body }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

export function useDeletePromoCode(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<void>(`/academio/promo_codes/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: codeRecordKey(id) });
      return client.invalidateQueries({ queryKey: ["academy"] });
    },
  });
}
