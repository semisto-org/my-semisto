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
  // L'entrée « Espace formateur » (v1 `academy_trainer_only`) : j'anime une activité Academy.
  espace_formateur?: boolean;
  // L'entrée « Semisto Experience » (v1 `trainer_only`) : formateur·rice Experience invité·e.
  espace_experience?: boolean;
  // L'entrée « Prendre l'identité » (v1 : menu de saut, superadmins seuls).
  superadmin?: boolean;
  // L'entrée « Rapports » (aperçu du menu v1, comptes de préversion).
  apercu_rapports?: boolean;
  // ISC-239 : pendant une prise d'identité : pour qui l'on agit, dans quel hub,
  // et si le bandeau est replié en languette (même état de session que la v1).
  impersonation?: { target_name: string; hub_name: string; collapsed: boolean } | null;
};

export const meQueryKey = ["me"] as const;

export function useMe() {
  return useQuery({
    queryKey: meQueryKey,
    queryFn: ({ signal }) => api<{ me: Me }>("/me", { signal }).then((r) => r.me),
    staleTime: 5 * 60 * 1000,
  });
}
