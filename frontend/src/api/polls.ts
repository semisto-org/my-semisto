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
  kind_label: string;
  ouvert: boolean;
  state_label: string;
  rows_label: string;
  until_date: string | null;
  reponses: number;
  answers_label: string;
  url: string;
};

export type PollList = {
  compte: string;
  subtitle: string;
  actions: { nouveau: string; outils: string };
  sondages: SummaryPoll[];
};

export type Column = { id: number; jour: string; date: string; heures: string | null; en_tete: boolean; oui: number; maybe: number };

export type Poll = {
  id: number;
  titre: string;
  sorte: Kind;
  kind_label: string;
  ouvert: boolean;
  state_label: string;
  description: string | null;
  reponses: number;
  answers_label: string;
  echeance: string | null;
  public_link: string;
  // La personne connectée a déjà répondu : le grand bouton devient « Modifier ma réponse ».
  i_answered: boolean;
  manageable: boolean;
  liens: { modifier: string; outils: string };
  suppression: { titre: string; impact: string };
  dates: { colonnes: Column[]; lignes: { id: number; nom: string; choix: Choice[] }[] } | null;
  questions: { id: number; libelle: string; reponses: { id: number; nom: string; texte: string }[] }[] | null;
  invites: { id: number; nom: string; has_answered: boolean }[];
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
  kind_label: string | null;
  titre: string;
  description: string;
  limit_date: string | null;
  lignes: Row[];
  invites: number[];
  candidates: { id: number; libelle: string }[];
  avertissement: string | null;
  sortes: { cle: Kind; libelle: string; help: string }[];
  texts: { example_title: string; lignes: string; rows_help: string; ajouter: string } | null;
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
