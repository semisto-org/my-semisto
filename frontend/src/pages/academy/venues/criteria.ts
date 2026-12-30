import { useSearchParams } from "react-router";
import type { OpenSession } from "../../../api/academyVenues";
import { NEEDS, ORIGINS, type Need } from "./fit";

// What one looks for lives in the address: it stays from the list to a sheet
// to the comparison and back, and can be sent to a colleague.

export const COMPARE_MAX = 3;
export const VENUES = "/academy/directory/venues";
const DEFAULT_PEOPLE = 15;
const DEFAULT_NEEDS: Need[] = ["room", "forest_garden"];

const number = (text: string | null) => (text && /^\d+$/.test(text) && Number(text) > 0 ? Number(text) : null);

export function useCriteria() {
  const [params, setParams] = useSearchParams();
  const asked = params.get("needs");
  const needs = asked === null ? DEFAULT_NEEDS : NEEDS.map((n) => n.key).filter((k) => asked.split(",").includes(k));
  const session = number(params.get("session"));
  const people = number(params.get("people")) ?? DEFAULT_PEOPLE;
  const compare = [...new Set((params.get("compare") ?? "").split(",").map(number))].filter((n) => n !== null).slice(0, COMPARE_MAX);
  const origin = ORIGINS.find((o) => o.key === params.get("from")) ?? ORIGINS[0]!;

  const set = (changes: Record<string, string | null>) =>
    setParams(
      (before) => {
        const next = new URLSearchParams(before);
        for (const [key, value] of Object.entries(changes)) {
          if (value === null) next.delete(key);
          else next.set(key, value);
        }
        return next;
      },
      { replace: true, preventScrollReset: true },
    );

  return {
    session,
    people,
    needs,
    compare,
    origin,
    selected: number(params.get("venue")),
    // The address of another venue screen, with what one looks for.
    to: (path = "", without: string[] = []) => {
      const kept = new URLSearchParams(params);
      without.forEach((k) => kept.delete(k));
      const query = kept.toString();
      return `${VENUES}${path}${query ? `?${query}` : ""}`;
    },
    setSession: (s: OpenSession | null) =>
      set({
        session: s ? String(s.id) : null,
        people: s?.people ? String(s.people) : null,
        needs: s?.needs_accommodation ? [...DEFAULT_NEEDS, "accommodation"].join(",") : null,
      }),
    setPeople: (n: number) => set({ people: String(Math.min(999, Math.max(1, n))) }),
    toggleNeed: (need: Need) => set({ needs: (needs.includes(need) ? needs.filter((n) => n !== need) : [...needs, need]).join(",") }),
    toggleCompare: (id: number) => {
      const next = compare.includes(id) ? compare.filter((n) => n !== id) : [...compare, id].slice(0, COMPARE_MAX);
      set({ compare: next.length ? next.join(",") : null });
    },
    clearCompare: () => set({ compare: null }),
    setOrigin: (key: string) => set({ from: key }),
    select: (id: number | null) => set({ venue: id === null ? null : String(id) }),
  };
}

export type Criteria = ReturnType<typeof useCriteria>;
