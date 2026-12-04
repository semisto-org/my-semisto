import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La charte des Semos et ses deux gestes (app/controllers/api/v1/my_semos_charter_controller.rb),
// comme l'écran My Semisto `semos#charter`, `#activate` et `#accept` : relire la
// charte, activer son portefeuille (c'est l'accepter) ou accepter sa nouvelle
// version. La version lue voyage avec le geste : un texte changé entre-temps
// est refusé par le serveur. Aucun X-Hub-Id : le portefeuille est global.

export type CharterArticle = { number: number; title: string; body: string };

export type SemosCharter = {
  title: string;
  version: number;
  articles: CharterArticle[];
  accepted: { version: number; on: string; text: string } | null;
  gesture: "activate" | "accept" | null;
  initial_credit_cents: number | null;
};

export type CharterGestureDone = { my_semos_charter: SemosCharter; message: string };

export function useSemosCharter() {
  return useQuery<SemosCharter>({
    queryKey: ["my-semos", "charter"],
    queryFn: ({ signal }) => api<{ my_semos_charter: SemosCharter }>("/my/semos/charter", { signal }).then((r) => r.my_semos_charter),
  });
}

// `gesture` : activer (pas encore de portefeuille) ou accepter une nouvelle version.
export function useCharterGesture() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ gesture, version }: { gesture: "activate" | "accept"; version: number }) =>
      api<CharterGestureDone>(gesture === "activate" ? "/my/semos/activation" : "/my/semos/charter_acceptance", {
        method: "POST",
        body: { charter_version: version, confirm: true },
      }),
    // Le portefeuille vient de s'ouvrir, ou la charte d'être acceptée.
    onSettled: () => client.invalidateQueries({ queryKey: ["my-semos"] }),
  });
}
