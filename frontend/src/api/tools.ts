import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// « Outils d'équipe » du hub courant (GET /my/tools) : une tuile par outil dont
// toute l'équipe se sert, sans droit d'app (v1 `/team-tools`).
export type Tool = { key: string; title: string; description: string; href: string; badge: string | null };
export type TeamTools = { title: string; subtitle: string; tools: Tool[] };

export function useTools() {
  return useQuery<TeamTools>({
    queryKey: ["my-outils"],
    queryFn: ({ signal }) => api<{ outils: TeamTools }>("/my/tools", { signal }).then((r) => r.outils),
  });
}
