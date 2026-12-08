import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { meQueryKey } from "./me";

// « Prendre l'identité d'un utilisateur » (v1 /network/impersonations), superadmins
// seulement : les sessions en cours, la recherche d'une personne (une ligne par
// personne et par hub) et le journal. Démarrer et quitter restent des gestes du
// serveur : il bascule les cookies de session de ce navigateur, puis l'écran
// recharge l'adresse qu'il rend (`redirect`).

export type PersonneDuJournal = { id: number; name: string };
export type SessionOuverte = {
  id: number;
  superadmin: PersonneDuJournal;
  target: PersonneDuJournal;
  hub: { id: number; name: string };
  started_at: string;
  stale: boolean;
};
export type SessionPassee = Omit<SessionOuverte, "stale"> & { ended_at: string; target_role: string | null; target_role_label: string | null };
export type Candidat = {
  user_id: number;
  name: string;
  display_name: string;
  email: string | null;
  hub: { id: number; name: string };
  role: string;
  role_label: string;
};
export type PrisesIdentite = {
  open: SessionOuverte[];
  query: string;
  results: Candidat[];
  truncated: boolean;
  results_max: number;
  journal: SessionPassee[];
};

export type Redirection = { redirect: string; message: string };

export function usePrisesIdentite(q: string) {
  return useQuery<PrisesIdentite>({
    queryKey: ["network", "impersonations", q],
    queryFn: ({ signal }) =>
      api<{ impersonations: PrisesIdentite }>(`/network/impersonations${q ? `?q=${encodeURIComponent(q)}` : ""}`, { signal }).then((r) => r.impersonations),
    placeholderData: keepPreviousData,
  });
}

export function useDemarrerPriseIdentite() {
  return useMutation({
    mutationFn: (v: { user_id: number; hub_id: number }) => api<Redirection>("/network/impersonations", { method: "POST", body: v }),
  });
}

export function useQuitterPriseIdentite() {
  return useMutation({ mutationFn: () => api<Redirection>("/impersonation", { method: "DELETE" }) });
}

// Replier / déplier le bandeau : le même état de session que la v1.
export function useBasculerBandeau() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ collapsed: boolean }>("/impersonation/banner", { method: "PATCH" }),
    onSuccess: () => client.invalidateQueries({ queryKey: meQueryKey }),
  });
}
