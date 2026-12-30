import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les Sondages des Outils d'équipe (GET /my/polls, GET /my/polls/{id}),
// dans le hub courant, avec la règle de l'écran v1 : tout membre lit ;
// clôturer, rouvrir et supprimer restent à qui le sondage dit `gerable`
// (l'auteur, un admin du hub, la coordination Academy), 403
// `poll_managers_only` sinon. Les types suivent les entrées OpenAPI.

export type Kind = "dates" | "questions";
export type Choice = "yes" | "maybe" | "no";

export type SummaryPoll = {
  id: number;
  titre: string;
  sorte: Kind;
  sorte_libelle: string;
  ouvert: boolean;
  etat_libelle: string;
  lignes_libelle: string;
  jusqu_au: string | null;
  reponses: number;
  reponses_libelle: string;
  url: string;
};

export type PollList = {
  compte: string;
  sous_titre: string;
  actions: { nouveau: string; outils: string };
  sondages: SummaryPoll[];
};

export type Column = { id: number; jour: string; date: string; heures: string | null; en_tete: boolean; oui: number; peut_etre: number };

export type Poll = {
  id: number;
  titre: string;
  sorte: Kind;
  sorte_libelle: string;
  ouvert: boolean;
  etat_libelle: string;
  description: string | null;
  reponses: number;
  reponses_libelle: string;
  echeance: string | null;
  lien_public: string;
  // La personne connectée a déjà répondu : le grand bouton devient « Modifier ma réponse ».
  j_ai_repondu: boolean;
  gerable: boolean;
  liens: { modifier: string; outils: string };
  suppression: { titre: string; impact: string };
  dates: { colonnes: Column[]; lignes: { id: number; nom: string; choix: Choice[] }[] } | null;
  questions: { id: number; libelle: string; reponses: { id: number; nom: string; texte: string }[] }[] | null;
  invites: { id: number; nom: string; a_repondu: boolean }[];
};

export function usePolls() {
  return useQuery<PollList>({
    queryKey: ["sondages"],
    queryFn: ({ signal }) => api<{ sondages: PollList }>("/my/polls", { signal }).then((r) => r.sondages),
  });
}

export function usePoll(id: string | undefined) {
  return useQuery<Poll>({
    queryKey: ["sondages", id],
    queryFn: ({ signal }) => api<{ sondage: Poll }>(`/my/polls/${id}`, { signal }).then((r) => r.sondage),
    enabled: Boolean(id && /^\d+$/.test(id)),
  });
}

// Clôturer ou rouvrir : la fiche relue revient dans la réponse.
export function useTogglePoll(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (action: "close" | "reopen") =>
      api<{ sondage: Poll; message: string }>(`/my/polls/${id}/${action}`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData(["sondages", String(id)], r.sondage);
      void client.invalidateQueries({ queryKey: ["sondages"], exact: true });
    },
  });
}

export function useDeletePoll(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ message: string }>(`/my/polls/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: ["sondages", String(id)] });
      void client.invalidateQueries({ queryKey: ["sondages"], exact: true });
    },
  });
}

// Le formulaire (GET /my/polls/new?kind=, GET /my/polls/{id}/edit).
export type Row = { id: number | null; date: string | null; debut: string; fin: string; libelle: string };

export type Form = {
  id: number | null;
  sorte: Kind | null;
  sorte_libelle: string | null;
  titre: string;
  description: string;
  date_limite: string | null;
  lignes: Row[];
  invites: number[];
  candidats: { id: number; libelle: string }[];
  avertissement: string | null;
  sortes: { cle: Kind; libelle: string; aide: string }[];
  textes: { titre_exemple: string; lignes: string; lignes_aide: string; ajouter: string } | null;
  liens: { retour: string; outils: string };
};

export function usePollForm(key: { sorte: string | null } | { id: string | undefined }) {
  const path = "id" in key ? `/my/polls/${key.id}/edit` : `/my/polls/new${key.sorte ? `?kind=${encodeURIComponent(key.sorte)}` : ""}`;
  return useQuery<Form>({
    queryKey: ["sondages", "formulaire", path],
    queryFn: ({ signal }) => api<{ formulaire: Form }>(path, { signal }).then((r) => r.formulaire),
    enabled: !("id" in key) || Boolean(key.id && /^\d+$/.test(key.id)),
    // Un formulaire se relit à chaque ouverture : les lignes et les invités ont pu changer.
    gcTime: 0,
  });
}

export type Sending = {
  kind?: Kind;
  title: string;
  description: string;
  closes_on: string;
  items: { id?: number; date?: string; start_time?: string; end_time?: string; label?: string }[];
  member_ids: number[];
};

export function useSavePoll(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: Sending) =>
      api<{ sondage: Poll; message: string }>(id ? `/my/polls/${id}` : "/my/polls", { method: id ? "PATCH" : "POST", body: body }),
    onSuccess: (r) => {
      client.setQueryData(["sondages", String(r.sondage.id)], r.sondage);
      void client.invalidateQueries({ queryKey: ["sondages"], exact: true });
    },
  });
}
