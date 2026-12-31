import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";

// L'onglet « Annuaire » de l'Academy (GET /my/academy/directory/…), réservé à la
// lentille `academio` (403 `insufficient_scope` sans elle). Les types suivent
// les entrées OpenAPI des mêmes routes. Une personne n'y porte que ce que
// l'écran v1 montre : nom, initiales, une ligne (e-mail, sinon téléphone),
// membre de l'ASBL, jour de la dernière visite.

export type Identity = {
  id: number;
  name: string;
  initials: string;
  organisation: boolean;
  row: string | null;
  url: string;
};

export type ShortSession = { id: number; name: string; url: string; from: string | null; until: string | null };

type Frame = { tabs: Tab[]; subtabs: Tab[] };
type Pages = { total: number; page: number; pages: number };

export type Participant = {
  contact: Identity;
  activities: { id: number; name: string; url: string }[];
  more_activities: number;
  feedbacks: number;
  balance_due_cents: number;
  asbl_member: boolean;
  last_visit: string | null;
};

export type Participants = Frame &
  Pages & {
    filters: {
      q: string;
      type_id: number | null;
      session_id: number | null;
      types: { id: number; name: string }[];
      sessions: { id: number; name: string; from: string | null }[];
    };
    people: Participant[];
  };

export type Trainer = {
  contact: Identity;
  next_one: ShortSession | null;
  upcoming: number;
  past: number;
  types: { id: number; name: string; color: string }[];
};

export type Trainers = Frame & Pages & { actions: { add: string }; people: Trainer[] };

export type NetworkContact = {
  contact: Identity;
  labels: string[];
  asbl_member: boolean;
  last_visit: string | null;
  comments: number;
};

export type OutsideDirectory = {
  total: number;
  contacts: { id: number; name: string; initials: string; organisation: boolean; email: string | null; phone: string | null; labels: string[] }[];
  create_url: string;
};

export type Network = Frame &
  Pages & {
    actions: { add: string };
    filters: { q: string; tag_id: number | null; labels: { id: number; name: string }[] };
    contacts: NetworkContact[];
    outside_directory: OutsideDirectory | null;
  };

export type DirectoryView = "participants" | "trainers" | "network";
type Answers = { participants: Participants; trainers: Trainers; network: Network };

export function useDirectory<V extends DirectoryView>(view: V, params: URLSearchParams, enabled = true) {
  const query = params.toString();
  return useQuery<Answers[V]>({
    queryKey: ["academy", "annuaire", view, query],
    queryFn: ({ signal }) =>
      api<{ academy_directory: Answers[V] }>(`/my/academy/directory/${view}${query ? `?${query}` : ""}`, { signal }).then((r) => r.academy_directory),
    // Filtrer ou changer de page garde la liste affichée le temps de lire la suivante.
    placeholderData: keepPreviousData,
    enabled,
  });
}

// « Ajouter à Academy » : un contact du hub trouvé par la recherche entre dans le Réseau.
export function useAddToNetwork() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ contact: { id: number; name: string }; message: string }>(`/my/academy/directory/network/${id}/add`, { method: "POST" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "annuaire"] }),
  });
}
