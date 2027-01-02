import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { InputAllocation, InputRow, OptionGroup } from "./administration";
import { readAmount } from "../lib/enteredAmount";

// What an expense or a revenue is split on (« Ventiler sur »): the Academy
// activities and the design projects, whose list comes from Terranova. The whole
// list fits in one answer, so it is searched here.

// `detail`: the day of an activity. `also`: the name the project had here, when
// Terranova calls it otherwise.
export type Target = { key: string; label: string; detail?: string; also?: string };
export type TargetGroupKey = "academy" | "design" | "past_activities" | "former_projects";
export type TargetGroup = { key: TargetGroupKey; label: string; options: Target[] };
export type AllocationTargets = { from_terranova: boolean; groups: TargetGroup[] };

const read = (signal?: AbortSignal) => api<{ allocation_targets: AllocationTargets }>("/my/administration/allocation_targets", { signal }).then((r) => r.allocation_targets);

export function useAllocationTargets(enabled: boolean) {
  return useQuery({ queryKey: ["administratif", "allocation-targets"], queryFn: ({ signal }) => read(signal), enabled, staleTime: 60_000 });
}

const bare = (t: string) => t.normalize("NFD").replace(/\p{Diacritic}/gu, "").toLowerCase();

// Every word typed has to be found, in any order.
export function searchIn(groups: TargetGroup[], text: string): TargetGroup[] {
  const words = bare(text).split(/\s+/).filter(Boolean);
  return groups
    .map((g) => ({ ...g, options: g.options.filter((o) => words.every((w) => bare(`${o.label} ${o.also ?? ""} ${o.detail ?? ""}`).includes(w))) }))
    .filter((g) => g.options.length > 0);
}

// The same choice in a cell of the tables.
export const searchTargets = (q: string, signal?: AbortSignal): Promise<OptionGroup[]> => read(signal).then((t) => searchIn(t.groups, q));

// ── The amounts ─────────────────────────────────────────────────────────────

export const blankAllocation = (amount = ""): InputAllocation => ({ id: null, project_id: "", amount_euros: amount, note: "" });

type Amounts = { vat_included: boolean; amount_euros: string; vat_rate: string; lines: InputRow[] };

// The amount excluding VAT of the piece being typed, null while it cannot be read.
export function amountToSplit({ vat_included, amount_euros, vat_rate, lines }: Amounts): number | null {
  const rows = lines.filter((l) => !l._destroy);
  if (rows.length) {
    const cents = rows.map((l) => readAmount(l.amount_euros));
    return cents.some((c) => c === null) ? null : cents.reduce<number>((sum, c) => sum + c!, 0);
  }
  const cents = readAmount(amount_euros);
  if (cents === null || !vat_included) return cents;
  const rate = Number(vat_rate);
  return Number.isFinite(rate) ? Math.round((cents * 100) / (100 + rate)) : null;
}

export const allocatedCents = (allocations: InputAllocation[]) => allocations.reduce((sum, a) => (a._destroy ? sum : sum + (readAmount(a.amount_euros) ?? 0)), 0);

// A line with an amount and nothing chosen would be dropped without a word.
export const incomplete = (allocations: InputAllocation[]) => allocations.some((a) => !a._destroy && !a.project_id && (readAmount(a.amount_euros) ?? 0) !== 0);
export const INCOMPLETE = "Choisis une activité ou un projet pour chaque ligne de « Ventiler sur », ou retire la ligne.";

// What goes to the server: neither a blank line, nor a new one taken off.
export const sentAllocations = (allocations: InputAllocation[]) => allocations.filter((a) => a.id || (!a._destroy && a.project_id));
