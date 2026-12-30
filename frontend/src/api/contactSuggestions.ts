import {
  keepPreviousData,
  useMutation,
  useQuery,
  useQueryClient,
} from "@tanstack/react-query";
import { api } from "./client";

// « À compléter » (2026-12-30): GET /my/contacts/suggestions and its gestures.

export type SuggestionKind =
  | "organisation"
  | "name"
  | "phone"
  | "email"
  | "place"
  | "new_contact";
export type SuggestionCard = {
  id: number;
  name: string;
  email: string | null;
  person: boolean;
  url: string;
};
export type SuggestionDetails = Record<string, string>;
export type Suggestion = {
  id: number;
  kind: SuggestionKind;
  source: "domain" | "registration" | "mail";
  evidence: string;
  seen_on: string | null;
  details: SuggestionDetails;
  contact: SuggestionCard | null;
  organisation: SuggestionCard | null;
  /** Read in one's own mailbox: nobody else sees it. */
  own: boolean;
};
export type Coverage = {
  people: number;
  with_organisation: number;
  with_email: number;
  with_phone: number;
  with_city: number;
  organisations: number;
  with_people: number;
};
export type Suggestions = {
  rows: Suggestion[];
  coverage: Coverage;
  mail: boolean;
  /** The address of one's own mailbox, if one is connected. */
  own_mailbox: string | null;
  looked_at: string | null;
};
export type Decision = { id: number; details?: SuggestionDetails };

const KEY = ["contacts", "suggestions"];
type Answer = { contact_suggestions: Suggestions };

export const useSuggestions = (enabled = true) =>
  useQuery<Suggestions>({
    queryKey: KEY,
    enabled,
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) =>
      api<Answer>("/my/contacts/suggestions", { signal }).then(
        (r) => r.contact_suggestions,
      ),
  });

export function useRefreshSuggestions() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (own_mailbox: boolean) =>
      api<Answer>("/my/contacts/suggestions/refresh", {
        method: "POST",
        body: { own_mailbox },
      }),
    onSuccess: (r) => client.setQueryData(KEY, r.contact_suggestions),
  });
}

export function useAcceptSuggestions() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (items: Decision[]) =>
      api<{ accepted: number; refused: { id: number; reason: string }[] }>(
        "/my/contacts/suggestions/accept",
        { method: "POST", body: { items } },
      ),
    // The cards themselves have changed.
    onSuccess: () => client.invalidateQueries({ queryKey: ["contacts"] }),
  });
}

export function useDismissSuggestions() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (ids: number[]) =>
      api<{ dismissed: number }>("/my/contacts/suggestions/dismiss", {
        method: "POST",
        body: { ids },
      }),
    onSuccess: () => client.invalidateQueries({ queryKey: KEY }),
  });
}
