import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// « Outils d'équipe » du hub courant (GET /my/outils) : une tuile par outil dont
// toute l'équipe se sert, sans droit d'app (v1 `/team-tools`).
export type Outil = { key: string; title: string; description: string; href: string; badge: string | null };
export type OutilsEquipe = { title: string; subtitle: string; tools: Outil[] };

export function useOutils() {
  return useQuery<OutilsEquipe>({
    queryKey: ["my-outils"],
    queryFn: ({ signal }) => api<{ outils: OutilsEquipe }>("/my/outils", { signal }).then((r) => r.outils),
  });
}
