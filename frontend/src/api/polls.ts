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
  title: string;
  kind: Kind;
  kind_label: string;
  opened: boolean;
  state_label: string;
  rows_label: string;
  until_date: string | null;
  replies: number;
  answers_label: string;
  url: string;
};

export type PollList = {
  account: string;
  subtitle: string;
  actions: { new_item: string; tools: string };
  polls: SummaryPoll[];
};

export type Column = { id: number; day: string; date: string; hours: string | null; at_top: boolean; yes: number; maybe: number };

export type Poll = {
  id: number;
  title: string;
  kind: Kind;
  kind_label: string;
  opened: boolean;
  state_label: string;
  description: string | null;
  replies: number;
  answers_label: string;
  due_date: string | null;
  public_link: string;
  // La personne connectée a déjà répondu : le grand bouton devient « Modifier ma réponse ».
  i_answered: boolean;
  manageable: boolean;
  links: { edit: string; tools: string };
  deletion: { title: string; impact: string };
  dates: { columns: Column[]; rows: { id: number; name: string; choice: Choice[] }[] } | null;
  questions: { id: number; label: string; replies: { id: number; name: string; text: string }[] }[] | null;
  invitees: { id: number; name: string; has_answered: boolean }[];
};

export function usePolls() {
  return useQuery<PollList>({
    queryKey: ["sondages"],
    queryFn: ({ signal }) => api<{ polls: PollList }>("/my/polls", { signal }).then((r) => r.polls),
  });
}

export function usePoll(id: string | undefined) {
  return useQuery<Poll>({
    queryKey: ["sondages", id],
    queryFn: ({ signal }) => api<{ poll: Poll }>(`/my/polls/${id}`, { signal }).then((r) => r.poll),
    enabled: Boolean(id && /^\d+$/.test(id)),
  });
}

// Clôturer ou rouvrir : la fiche relue revient dans la réponse.
export function useTogglePoll(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (action: "close" | "reopen") =>
      api<{ poll: Poll; message: string }>(`/my/polls/${id}/${action}`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData(["sondages", String(id)], r.poll);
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
export type Row = { id: number | null; date: string | null; start: string; finish: string; label: string };

export type Form = {
  id: number | null;
  kind: Kind | null;
  kind_label: string | null;
  title: string;
  description: string;
  limit_date: string | null;
  rows: Row[];
  invitees: number[];
  candidates: { id: number; label: string }[];
  warning: string | null;
  kinds: { key: Kind; label: string; help: string }[];
  texts: { example_title: string; rows: string; rows_help: string; add: string } | null;
  links: { return_to: string; tools: string };
};

export function usePollForm(key: { kind: string | null } | { id: string | undefined }) {
  const path = "id" in key ? `/my/polls/${key.id}/edit` : `/my/polls/new${key.kind ? `?kind=${encodeURIComponent(key.kind)}` : ""}`;
  return useQuery<Form>({
    queryKey: ["sondages", "formulaire", path],
    queryFn: ({ signal }) => api<{ form: Form }>(path, { signal }).then((r) => r.form),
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
      api<{ poll: Poll; message: string }>(id ? `/my/polls/${id}` : "/my/polls", { method: id ? "PATCH" : "POST", body: body }),
    onSuccess: (r) => {
      client.setQueryData(["sondages", String(r.poll.id)], r.poll);
      void client.invalidateQueries({ queryKey: ["sondages"], exact: true });
    },
  });
}
