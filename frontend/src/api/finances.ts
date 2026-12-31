import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La lentille Finances (v2), en lecture, réservée au droit `financio` du hub.
// Les types suivent l'entrée OpenAPI de GET /my/finances/overview. Les montants
// arrivent formatés (comme la v1) : l'écran n'en recalcule aucun.

export type LineCalculation = { op: string | null; label: string; value: string | null; url: string | null; hint: string | null };

// « D'où vient ce chiffre ? » : le détail d'un montant calculé.
export type Calculation = {
  title: string;
  open_label: string;
  lines: LineCalculation[];
  more: number;
  more_text: string | null;
  hover_count: number;
  hover_more_text: string | null;
  result: LineCalculation | null;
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
  ask_url: string | null;
};

type Kpi = { label: string; value: string; sub: string | null; calculation: Calculation | null };

export type Verdict = "ok" | "watch" | "tight" | "unknown";

export type FinancesOverview = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  year: number;
  years: number[];
  verdict?: { key: Verdict; title: string; text: string; consolidated: string | null };
  kpis?: { available: Kpi; autonomy: Kpi; result: Kpi & { negative: boolean }; to_collect: Kpi & { late: boolean } };
  // Heights are percents of the scale, the three projected months come last.
  months?: {
    title: string;
    revenues: string;
    expenses: string;
    projected: string | null;
    note: string | null;
    ticks: { label: string; percent: number }[];
    items: { letter: string; projected: boolean; revenues: number; expenses: number; tip: string }[];
  };
  poles?: {
    title: string;
    columns: Record<"pole" | "revenues" | "expenses" | "result", string>;
    rows: { label: string; color: string | null; revenues: string; expenses: string; result: string; negative: boolean }[];
  } | null;
  decide?: { key: "late" | "quotes" | "documents" | "without_pole" | "budget"; title: string; detail: string; url: string }[];
  time?: { title: string; rows: { label: string; hours: string; share: number }[] } | null;
  board_sheet_url?: string;
};

export function useFinancesOverview(structureId: string | null, year: string | null, enabled: boolean) {
  const params = new URLSearchParams({ ...(structureId && { structure_id: structureId }), ...(year && { year }) }).toString();
  const query = params ? `?${params}` : "";
  return useQuery<FinancesOverview>({
    queryKey: ["finances", "overview", structureId, year],
    queryFn: ({ signal }) => api<{ finances_overview: FinancesOverview }>(`/my/finances/overview${query}`, { signal }).then((r) => r.finances_overview),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// ── Trésorerie (F2) ─────────────────────────────────────────────────────────

export type ProjectionCell = { value: string; tone: "strong" | "zero" | "plus" | "minus"; calculation: Calculation | null };

export type OutstandingList = {
  title: string;
  total: string;
  calculation: Calculation;
  empty: string;
  items: { id: number; name: string; who: string | null; due: string; late: string | null; amount: string }[];
  more: string | null;
};

export type PlannedItem = { id: number; due: string; name: string; by: string | null; amount: string; mine: boolean };

export type FinancesTreasury = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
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
  accounts?: {
    title: string;
    total_label: string;
    total: string;
    calculation: Calculation;
    items: { id: number; name: string; structure: string | null; balance: string; negative: boolean; bar: number; last_movement: string }[];
  };
  projection?: {
    title: string;
    hint: string;
    line: string;
    months: string[];
    rows: { key: string; label: string; hint: string | null; strong: boolean; cells: ProjectionCell[] }[];
    threshold: { label: string; cells: { below: boolean; text: string }[] } | null;
    method: string;
  };
  receivables?: OutstandingList;
  payables?: OutstandingList;
  planned?: {
    title: string;
    add: string;
    empty: string;
    withdraw: string;
    withdraw_confirm: string;
    withdrawn: string;
    not_yours: string;
    items: PlannedItem[];
  };
};

const withStructure = (structureId: string | null) => (structureId ? `?${new URLSearchParams({ structure_id: structureId })}` : "");

export function useFinancesTreasury(structureId: string | null, enabled: boolean) {
  return useQuery<FinancesTreasury>({
    queryKey: ["finances", "treasury", structureId],
    queryFn: ({ signal }) =>
      api<{ finances_treasury: FinancesTreasury }>(`/my/finances/treasury${withStructure(structureId)}`, { signal }).then((r) => r.finances_treasury),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// ── « Signaler une dépense prévue » (F2) ────────────────────────────────────

export type PlannedExpenseForm = {
  frame: FinancesFrame;
  // Posés par le hook depuis `labels`, pour le cadre de la lentille.
  title: string;
  subtitle: string;
  labels: Record<
    | "title"
    | "subtitle"
    | "name"
    | "name_placeholder"
    | "amount"
    | "amount_hint"
    | "date"
    | "pole"
    | "no_pole"
    | "structure"
    | "category"
    | "no_category"
    | "explain"
    | "submit"
    | "cancel",
    string
  >;
  created: string;
  default_structure_id: string | null;
  min_date: string;
  poles: { id: string; label: string }[];
  structures: { id: string; name: string }[];
  categories: string[];
};

export function usePlannedExpenseForm(structureId: string | null, enabled: boolean) {
  return useQuery<PlannedExpenseForm>({
    queryKey: ["finances", "planned-expense-form", structureId],
    queryFn: ({ signal }) =>
      api<{ finances_planned_expense_form: Omit<PlannedExpenseForm, "title" | "subtitle"> }>(
        `/my/finances/planned_expense_form${withStructure(structureId)}`,
        { signal },
      ).then(({ finances_planned_expense_form: f }) => ({ ...f, title: f.labels.title, subtitle: f.labels.subtitle })),
    enabled,
  });
}

// Le montant part tel que la personne l'a écrit, relu au format serveur
// (`toInput`) : le serveur le lit avec le même `EnteredAmount`, TVA comprise.
export type PlannedExpenseInput = {
  name: string;
  amount_excl_vat_euros: string;
  payment_date: string;
  structure_id: string;
  pole_id: string;
  category: string;
};

export function useCreatePlannedExpense() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (input: PlannedExpenseInput) =>
      api<{ expense: { id: number; structure_id: number } }>("/financio/planned_expenses", { method: "POST", body: input }).then((r) => r.expense),
    onSuccess: () => client.invalidateQueries({ queryKey: ["finances"] }),
  });
}

export function useWithdrawPlannedExpense() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<void>(`/financio/planned_expenses/${id}`, { method: "DELETE" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["finances"] }),
  });
}

// ── Recettes et dépenses, et les pièces (F3) ────────────────────────────────

export type Periods = { label: string; items: { key: string; label: string; current: boolean }[] };

export type FinancesLedger = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  periods: Periods;
  totals?: { key: "revenues" | "expenses" | "result"; label: string; value: string; negative: boolean; sub: string; calculation: Calculation | null }[];
  hundred?: { key: "revenues" | "expenses"; title: string; empty: string; parts: { label: string; share: number; unclassified: boolean }[] }[];
  lines?: {
    key: "revenues" | "expenses";
    title: string;
    previous: string;
    all_records: string;
    all_records_url: string;
    coverage: string | null;
    items: {
      label: string;
      unclassified: boolean;
      url: string;
      delta: string | null;
      delta_tone: "good" | "bad" | "neutral" | null;
      value: string;
      calculation: Calculation | null;
      bar: number;
      previous_bar: number;
    }[];
  }[];
  team?: {
    title: string;
    hint: string;
    empty: string;
    columns: Record<"person" | "paid" | "billable" | "semos", string>;
    not_member: string;
    rows: { name: string; member: boolean; paid: string; paid_calculation: Calculation | null; billable: string; semos: string }[];
  };
};

type Filter = { label: string; all: string; current: string; options: { value: string; label: string }[] };

export type FinancesRecords = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  periods: Periods;
  kinds: { key: "expenses" | "revenues"; label: string; current: boolean }[];
  filters: { category: Filter; pole: Filter; clear: string };
  summary: string;
  columns: Record<"date" | "label" | "who" | "pole" | "category" | "amount" | "document", string>;
  empty: string;
  records: {
    id: number;
    date: string;
    name: string;
    who: string;
    poles: string;
    category: string;
    amount: string;
    document: { label: string; url: string } | null;
    missing: string | null;
  }[];
  pagination: { label: string; page: number; pages: number; text: string };
};

// Les paramètres de l'adresse de l'écran, passés tels quels à l'API.
const LEDGER_PARAMS = ["structure_id", "period"];
const PARAMS_RECORDS = ["structure_id", "period", "kind", "category", "pole", "common", "page"];
const chosen = (search: URLSearchParams, keys: string[]) => {
  const out = new URLSearchParams();
  for (const k of keys) {
    const v = search.get(k);
    if (v) out.set(k, v);
  }
  return out.toString();
};

export function useFinancesLedger(search: URLSearchParams, enabled: boolean) {
  const q = chosen(search, LEDGER_PARAMS);
  return useQuery<FinancesLedger>({
    queryKey: ["finances", "ledger", q],
    queryFn: ({ signal }) => api<{ finances_ledger: FinancesLedger }>(`/my/finances/ledger${q ? `?${q}` : ""}`, { signal }).then((r) => r.finances_ledger),
    enabled,
    placeholderData: keepPreviousData,
  });
}

export function useFinancesRecords(search: URLSearchParams, enabled: boolean) {
  const q = chosen(search, PARAMS_RECORDS);
  return useQuery<FinancesRecords>({
    queryKey: ["finances", "pieces", q],
    queryFn: ({ signal }) => api<{ finances_records: FinancesRecords }>(`/my/finances/records${q ? `?${q}` : ""}`, { signal }).then((r) => r.finances_records),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// ── Qui fait vivre quoi (F4) ────────────────────────────────────────────────

export type FinancesPoles = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  periods: Periods;
  pots: {
    title: string;
    hint: string;
    empty: string;
    any: boolean;
    items: { kind: "common" | "pole" | "project"; label: string; value: string; negative: boolean; closings: string }[];
  };
  waterfall?: {
    title: string;
    hint: string;
    height: number;
    zero: number;
    coverage: string[];
    bars: {
      label: string;
      kind: "pole" | "outside" | "common" | "result";
      value: string;
      negative: boolean;
      bottom: number;
      height: number;
      value_bottom: number;
      calculation: Calculation | null;
    }[];
  };
  cards?: {
    id: number;
    label: string;
    unlinked: boolean;
    unlinked_text: string | null;
    figures: { key: "revenues" | "direct" | "contribution"; label: string; value: string; calculation: Calculation | null }[];
    hours: {
      text: string;
      split: string;
      billable_bar: number;
      semos_bar: number;
      per_hour_label: string;
      per_hour: string;
      per_hour_calculation: Calculation | null;
    } | null;
  }[];
  common?: { title: string; hint: string; total: string; items: { label: string; value: string; share: string; url: string }[] };
};

export function useFinancesPoles(search: URLSearchParams, enabled: boolean) {
  const q = chosen(search, LEDGER_PARAMS);
  return useQuery<FinancesPoles>({
    queryKey: ["finances", "poles", q],
    queryFn: ({ signal }) => api<{ finances_poles: FinancesPoles }>(`/my/finances/poles${q ? `?${q}` : ""}`, { signal }).then((r) => r.finances_poles),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// ── Les Semos (F5) ──────────────────────────────────────────────────────────

export type FinancesSemos = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  open: boolean;
  not_open?: string;
  kpis?: { key: "circulation" | "pot" | "ratio" | "floor"; label: string; value: string; sub: string | null; good: boolean }[];
  chain?: { ok: boolean; text: string };
  flags?: {
    labels: Record<"title" | "hint" | "empty" | "clear" | "reject" | "note_label" | "note_placeholder" | "reject_submit" | "reviewed_title" | "own" | "own_alone", string>;
    cleared: string;
    rejected: string;
    note_required: string;
    // `own` : la ligne est celle de la personne qui regarde. Elle la voit, sans
    // geste : quelqu'un d'autre décide (le serveur refuse en 403 `own_flag`).
    // `alone` : personne d'autre n'a le droit Finances.
    to_review: { id: number; user: string; line: string; reason: string; own: boolean; alone: boolean }[];
    reviewed: { id: number; user: string; line: string; cleared: boolean; decision: string }[];
  };
  months?: {
    title: string;
    hint: string;
    columns: Record<"month" | "created" | "exchanged" | "melted" | "absorbed" | "ratio", string>;
    rows: { month: string; created: string; created_parts: string | null; exchanged: string; melted: string; absorbed: string; ratio: string }[];
    total: { label: string; created: string; exchanged: string; melted: string; absorbed: string; ratio: string };
  };
  poles?: { title: string; empty: string; items: { label: string; color: string; value: string }[] };
  history?: { title: string; hint: string; items: { label: string; value: string; sub: string | null }[] } | null;
};

// Les chiffres sont ceux du hub ; la structure ne choisit que le cadre (le
// sélecteur et la fraîcheur), comme en v1.
export function useFinancesSemos(structureId: string | null, enabled: boolean) {
  return useQuery<FinancesSemos>({
    queryKey: ["finances", "semos", structureId],
    queryFn: ({ signal }) => api<{ finances_semos: FinancesSemos }>(`/my/finances/semos${withStructure(structureId)}`, { signal }).then((r) => r.finances_semos),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// La relecture d'une ligne retenue : valider, ou écarter avec un mot.
export function useReviewSemosFlag() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, decision, note }: { id: number; decision: "clear" | "reject"; note?: string }) =>
      api<unknown>(`/financio/semos/flags/${id}/${decision}`, { method: "PATCH", body: decision === "reject" ? { note } : {} }),
    onSettled: () => client.invalidateQueries({ queryKey: ["finances", "semos"] }),
  });
}

// ── « Décider ensemble » (F6) ───────────────────────────────────────────────

export type FinancesDecided = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  signals: {
    title: string;
    none: string;
    items: {
      key: "below_threshold" | "late_receivables" | "pending_quotes" | "missing_documents";
      level: "watch" | "act" | "follow";
      level_label: string;
      title: string;
      body: string | null;
      items: { label: string; days: string; amount: string }[];
      moves: { label: string; url: string | null }[];
    }[];
  };
  // Le point de départ du brouillon « Et si… ? » : rien n'est enregistré.
  simulator: {
    title: string;
    hint: string;
    spend: string;
    spend_hint: string;
    extra: string;
    extra_hint: string;
    margin: string;
    ok: string;
    below: string;
    threshold_label: string;
    method: string;
    threshold_cents: number;
    spend_max_cents: number;
    extra_max_cents: number;
    step_cents: number;
    months: { label: string; end_cents: number }[];
  } | null;
  actions: { title: string; body: string; planned: string; planned_url: string; ask: string; ask_url: string | null };
};

export function useFinancesDecided(structureId: string | null, enabled: boolean) {
  return useQuery<FinancesDecided>({
    queryKey: ["finances", "decide", structureId],
    queryFn: ({ signal }) => api<{ finances_decide: FinancesDecided }>(`/my/finances/decide${withStructure(structureId)}`, { signal }).then((r) => r.finances_decide),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// ── « Coûts et budget » (F6) ────────────────────────────────────────────────

type Figure = { value: string; calculation: Calculation | null };

export type FinancesUnitCosts = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  no_data: string;
  trainings: {
    title: string;
    hint: string;
    columns: Record<"training" | "participants" | "revenue_pp" | "cost_pp" | "margin_pp", string>;
    rows: { id: number; name: string; url: string; totals: string; participants: string; revenue_pp: Figure; cost_pp: Figure; margin_pp: Figure & { negative: boolean } }[];
  };
  designs: {
    title: string;
    hint: string;
    none: string;
    missing: string | null;
    columns: Record<"project" | "area" | "expenses" | "hours" | "per_m2", string>;
    rows: { id: number; name: string; url: string; area: string; expenses: string; hours: string; per_m2: Figure }[];
  };
  budget: {
    title: string;
    export: string;
    export_url: string;
    hint: string;
    poles: {
      label: string;
      revenues: string;
      expenses: string;
      result: string;
      negative: boolean;
      lines: { kind: "revenue" | "expense"; kind_label: string; category: string; amount: string }[];
    }[];
  };
};

export function useFinancesUnitCosts(structureId: string | null, enabled: boolean) {
  return useQuery<FinancesUnitCosts>({
    queryKey: ["finances", "unit_costs", structureId],
    queryFn: ({ signal }) =>
      api<{ finances_unit_costs: FinancesUnitCosts }>(`/my/finances/unit_costs${withStructure(structureId)}`, { signal }).then((r) => r.finances_unit_costs),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// ── « Nos kilomètres » (F7) ─────────────────────────────────────────────────

export type FinancesMileage = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  periods: Periods;
  empty: string | null;
  kpis?: { key: "km" | "cost" | "co2" | "shared"; label: string; value: string; sub: string; tone: "plus" | "minus" | null; calculation: Calculation | null }[];
  months?: {
    title: string;
    hint: string;
    legend: { label: string; color: string | null }[];
    items: { month: string; label: string; km: string | null; per_hour: string | null; parts: { label: string; color: string | null; km: string; height: number }[] }[];
  };
  missions?: {
    title: string;
    columns: Record<"mission" | "pole" | "km" | "trips" | "per_trip" | "hours" | "per_hour", string>;
    no_hours: string;
    rows: { name: string; pole: string; km: string; trips: string; per_trip: string; hours: string; per_hour: string | null; per_hour_bar: number | null }[];
  };
  drivers?: { title: string; rate: string; hint: string; items: { name: string; trips: string; km: string; amount: string; bar: number }[] };
  shared?: {
    title: string;
    hint: string;
    columns: Record<"day" | "mission" | "avoidable", string>;
    items: { day: string; mission: string; cars: string; avoidable: string }[];
  };
  coverage?: string | null;
};

export function useFinancesMileage(search: URLSearchParams, enabled: boolean) {
  const q = chosen(search, LEDGER_PARAMS);
  return useQuery<FinancesMileage>({
    queryKey: ["finances", "mileage", q],
    queryFn: ({ signal }) => api<{ finances_mileage: FinancesMileage }>(`/my/finances/mileage${q ? `?${q}` : ""}`, { signal }).then((r) => r.finances_mileage),
    enabled,
    placeholderData: keepPreviousData,
  });
}

// ── « Comment lire ces chiffres » (F7) ──────────────────────────────────────

export type FinancesMethod = {
  frame: FinancesFrame;
  title: string;
  subtitle: string;
  trust: { title: string; items: { value: string; label: string }[] } | null;
  sources: { title: string; items: { key: string; name: string; what: string; state: "fresh" | "stale" | "never"; last: string }[] };
  bridge: {
    title: string;
    intro: string;
    note: string;
    columns: Record<"step" | "revenues" | "expenses", string>;
    rows: { key: string; label: string; total: boolean; revenues: string; expenses: string }[];
  } | null;
  agreements: { title: string; items: { title: string; body: string }[] };
  shows: { title: string; items: string[] };
  accounts: { title: string; body: string };
  glossary: { title: string; items: { term: string; definition: string }[] };
};

export function useFinancesMethod(structureId: string | null, enabled: boolean) {
  return useQuery<FinancesMethod>({
    queryKey: ["finances", "method", structureId],
    queryFn: ({ signal }) => api<{ finances_method: FinancesMethod }>(`/my/finances/method${withStructure(structureId)}`, { signal }).then((r) => r.finances_method),
    enabled,
    placeholderData: keepPreviousData,
  });
}
