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
  nom: string;
  initiales: string;
  organisation: boolean;
  ligne: string | null;
  url: string;
};

export type ShortSession = { id: number; nom: string; url: string; du: string | null; au: string | null };

type Frame = { onglets: Tab[]; sous_onglets: Tab[] };
type Pages = { total: number; page: number; pages: number };

export type Participant = {
  contact: Identity;
  activites: { id: number; nom: string; url: string }[];
  activites_en_plus: number;
  retours: number;
  solde_du_cents: number;
  membre_asbl: boolean;
  derniere_visite: string | null;
};

export type Participants = Frame &
  Pages & {
    filtres: {
      q: string;
      type_id: number | null;
      session_id: number | null;
      types: { id: number; nom: string }[];
      sessions: { id: number; nom: string; du: string | null }[];
    };
    personnes: Participant[];
  };

export type Trainer = {
  contact: Identity;
  prochaine: ShortSession | null;
  a_venir: number;
  passees: number;
  types: { id: number; nom: string; couleur: string }[];
};

export type Trainers = Frame & Pages & { actions: { ajouter: string }; personnes: Trainer[] };

export type NetworkContact = {
  contact: Identity;
  etiquettes: string[];
  membre_asbl: boolean;
  derniere_visite: string | null;
  commentaires: number;
};

export type OutsideDirectory = {
  total: number;
  contacts: { id: number; nom: string; initiales: string; organisation: boolean; email: string | null; telephone: string | null; etiquettes: string[] }[];
  creer_url: string;
};

export type Network = Frame &
  Pages & {
    actions: { ajouter: string };
    filtres: { q: string; tag_id: number | null; etiquettes: { id: number; nom: string }[] };
    contacts: NetworkContact[];
    hors_annuaire: OutsideDirectory | null;
  };

export type DirectoryView = "participants" | "trainers" | "network";
type Answers = { participants: Participants; trainers: Trainers; network: Network };

export function useDirectory<V extends DirectoryView>(view: V, params: URLSearchParams, enabled = true) {
  const query = params.toString();
  return useQuery<Answers[V]>({
    queryKey: ["academy", "annuaire", view, query],
    queryFn: ({ signal }) =>
      api<{ academy_annuaire: Answers[V] }>(`/my/academy/directory/${view}${query ? `?${query}` : ""}`, { signal }).then((r) => r.academy_annuaire),
    // Filtrer ou changer de page garde la liste affichée le temps de lire la suivante.
    placeholderData: keepPreviousData,
    enabled,
  });
}

// « Ajouter à Academy » : un contact du hub trouvé par la recherche entre dans le Réseau.
export function useAddToNetwork() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ contact: { id: number; nom: string }; message: string }>(`/my/academy/directory/network/${id}/add`, { method: "POST" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "annuaire"] }),
  });
}
