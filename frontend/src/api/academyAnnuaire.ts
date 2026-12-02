import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// L'onglet « Annuaire » de l'Academy (GET /my/academy/annuaire/…), réservé à la
// lentille `academio` (403 `insufficient_scope` sans elle). Les types suivent
// les entrées OpenAPI des mêmes routes. Une personne n'y porte que ce que
// l'écran v1 montre : nom, initiales, une ligne (e-mail, sinon téléphone),
// membre de l'ASBL, jour de la dernière visite.

export type Identite = {
  id: number;
  nom: string;
  initiales: string;
  organisation: boolean;
  ligne: string | null;
  url: string;
};

export type SessionCourte = { id: number; nom: string; url: string; du: string | null; au: string | null };

type Cadre = { onglets: Onglet[]; sous_onglets: Onglet[] };
type Pages = { total: number; page: number; pages: number };

export type Participant = {
  contact: Identite;
  activites: { id: number; nom: string; url: string }[];
  activites_en_plus: number;
  retours: number;
  solde_du_cents: number;
  membre_asbl: boolean;
  derniere_visite: string | null;
};

export type Participants = Cadre &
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

export type Formateur = {
  contact: Identite;
  prochaine: SessionCourte | null;
  a_venir: number;
  passees: number;
  types: { id: number; nom: string; couleur: string }[];
};

export type Formateurs = Cadre & Pages & { actions: { ajouter: string }; personnes: Formateur[] };

export type Lieu = { id: number; nom: string; prochaine: SessionCourte | null; a_venir: number; passees: number; fiche_url: string };

export type Lieux = Cadre & { actions: { ajouter: string }; lieux: Lieu[] };

export type ContactReseau = {
  contact: Identite;
  etiquettes: string[];
  membre_asbl: boolean;
  derniere_visite: string | null;
  commentaires: number;
};

export type HorsAnnuaire = {
  total: number;
  contacts: { id: number; nom: string; initiales: string; organisation: boolean; email: string | null; telephone: string | null; etiquettes: string[] }[];
  creer_url: string;
};

export type Reseau = Cadre &
  Pages & {
    actions: { ajouter: string };
    filtres: { q: string; tag_id: number | null; etiquettes: { id: number; nom: string }[] };
    contacts: ContactReseau[];
    hors_annuaire: HorsAnnuaire | null;
  };

export type VueAnnuaire = "participants" | "formateurs" | "lieux" | "reseau";
type Reponses = { participants: Participants; formateurs: Formateurs; lieux: Lieux; reseau: Reseau };

export function useAnnuaire<V extends VueAnnuaire>(vue: V, params: URLSearchParams, enabled = true) {
  const requete = params.toString();
  return useQuery<Reponses[V]>({
    queryKey: ["academy", "annuaire", vue, requete],
    queryFn: ({ signal }) =>
      api<{ academy_annuaire: Reponses[V] }>(`/my/academy/annuaire/${vue}${requete ? `?${requete}` : ""}`, { signal }).then((r) => r.academy_annuaire),
    // Filtrer ou changer de page garde la liste affichée le temps de lire la suivante.
    placeholderData: keepPreviousData,
    enabled,
  });
}

// « Ajouter à Academy » : un contact du hub trouvé par la recherche entre dans le Réseau.
export function useAjouterAuReseau() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ contact: { id: number; nom: string }; message: string }>(`/my/academy/annuaire/reseau/${id}/ajouter`, { method: "POST" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "annuaire"] }),
  });
}
