import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

export type Hub = { id: number; name: string; role: string; default: boolean };

export type Me = {
  id: number;
  name: string;
  first_name: string | null;
  last_name: string | null;
  email: string;
  kind: string;
  current_hub: { id: number; name: string };
  hubs: Hub[];
  grants: string[];
  // Une porte sur l'Espace Membre (l'interrupteur « Membre / Hub » de la v1).
  espace_membre: boolean;
};

export const meQueryKey = ["me"] as const;

export function useMe() {
  return useQuery({
    queryKey: meQueryKey,
    queryFn: ({ signal }) => api<{ me: Me }>("/me", { signal }).then((r) => r.me),
    staleTime: 5 * 60 * 1000,
  });
}
