import {
  keepPreviousData,
  useMutation,
  useQuery,
  useQueryClient,
} from "@tanstack/react-query";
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
export type SessionPassee = Omit<SessionOuverte, "stale"> & {
  ended_at: string;
  target_role: string | null;
  target_role_label: string | null;
};
export type Candidat = {
  user_id: number;
  name: string;
  display_name: string;
  email: string | null;
  hub: { id: number; name: string };
  role: string;
  role_label: string;
};
// Un membre NON ACTIF : aucune adhésion d'équipe, il n'a que l'Espace Membre.
// On n'entre pas dans un hub en son nom, on ouvre son Espace Membre.
export type CandidatEspaceMembre = {
  member_id: number;
  name: string;
  email: string | null;
  hubs: { id: number; name: string }[];
  role_label: string;
};
export type PrisesIdentite = {
  open: SessionOuverte[];
  query: string;
  results: Candidat[];
  truncated: boolean;
  results_max: number;
  portal_results: CandidatEspaceMembre[];
  portal_truncated: boolean;
  journal: SessionPassee[];
};

export type Redirection = { redirect: string; message: string };

export function usePrisesIdentite(q: string) {
  return useQuery<PrisesIdentite>({
    queryKey: ["network", "impersonations", q],
    queryFn: ({ signal }) =>
      api<{ impersonations: PrisesIdentite }>(
        `/network/impersonations${q ? `?q=${encodeURIComponent(q)}` : ""}`,
        { signal },
      ).then((r) => r.impersonations),
    placeholderData: keepPreviousData,
  });
}

export function useDemarrerPriseIdentite() {
  return useMutation({
    mutationFn: (v: { user_id: number; hub_id: number }) =>
      api<Redirection>("/network/impersonations", { method: "POST", body: v }),
  });
}

// L'adresse rendue est la connexion du portail par un jeton d'impersonation de 5 minutes.
export function useOuvrirEspaceMembre() {
  return useMutation({
    mutationFn: (v: { member_id: number }) =>
      api<{ redirect: string }>("/network/impersonations/member_portal", {
        method: "POST",
        body: v,
      }),
  });
}

export function useQuitterPriseIdentite() {
  return useMutation({
    mutationFn: () => api<Redirection>("/impersonation", { method: "DELETE" }),
  });
}

// Replier / déplier le bandeau : le même état de session que la v1.
export function useBasculerBandeau() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () =>
      api<{ collapsed: boolean }>("/impersonation/banner", { method: "PATCH" }),
    onSuccess: () => client.invalidateQueries({ queryKey: meQueryKey }),
  });
}

// « Fusionner des personnes » (v1 /adminland/people_merges, #549). Deux portées :
//   · `reseau` : les superadmins, toutes les personnes de tous les hubs (`/network/people_merges`) ;
//   · `hub` : les admins du hub, les humains de CE hub (`/adminland/people_merges`), un compte présent dans un
//     autre hub exigeant un superadmin (`hors_portee`).
// Geste d'écran côté réseau, refusé pendant une prise d'identité. DÉFINITIF : le récapitulatif chiffré
// (`dry_run`) précède toujours la fusion, que l'écran confirme.
export type PorteeFusion = "reseau" | "hub";
const baseFusion = (portee: PorteeFusion) =>
  portee === "hub" ? "/adminland/people_merges" : "/network/people_merges";
const cleFusion = (portee: PorteeFusion) =>
  portee === "hub" ? "hub_people_merges" : "network";

export type PersonneFusionnable = {
  id: number;
  name: string;
  display_name: string;
  email: string | null;
  hubs: { id: number; name: string }[];
  // Portée `hub` : le compte est aussi dans un autre hub, seul un superadmin le fusionne.
  hors_portee?: boolean;
};
export type RechercheFusion = {
  query: string;
  results: PersonneFusionnable[];
  truncated: boolean;
  results_max: number;
};
export type RecapFusion = {
  recordings: number;
  events: number;
  comments: number;
  boosts: number;
  subscriptions: number;
  assignments: number;
  timesheet_hours: number;
  enrollments: number;
  double_paid_hubs: string[];
};
export type ApercuFusion = {
  preview: RecapFusion;
  survivor: PersonneFusionnable;
  absorbed: PersonneFusionnable & { alias_email: string };
};

export function useRechercheFusion(q: string, portee: PorteeFusion = "reseau") {
  return useQuery<RechercheFusion>({
    queryKey: [cleFusion(portee), "people_merges", "search", q],
    queryFn: ({ signal }) =>
      api<{ people_merges: RechercheFusion }>(
        `${baseFusion(portee)}?q=${encodeURIComponent(q)}`,
        { signal },
      ).then((r) => r.people_merges),
    enabled: q.length >= 2,
    placeholderData: keepPreviousData,
  });
}

// Les deux comptes déjà choisis par la page v1 (`survivor_id`, `absorbed_id`), relus DANS le hub : un id inconnu
// ou d'un autre hub ne revient pas.
export function usePersonnesFusionPrechoisies(ids: number[]) {
  return useQuery<PersonneFusionnable[]>({
    queryKey: ["hub_people_merges", "ids", ids.join(",")],
    queryFn: ({ signal }) =>
      api<{ people_merges: RechercheFusion }>(
        `/adminland/people_merges?ids=${ids.join(",")}`,
        { signal },
      ).then((r) => r.people_merges.results),
    enabled: ids.length > 0,
    retry: false,
  });
}

export function useApercuFusion(
  survivorId: number | null,
  absorbedId: number | null,
  portee: PorteeFusion = "reseau",
) {
  return useQuery<ApercuFusion>({
    queryKey: [
      cleFusion(portee),
      "people_merges",
      "preview",
      survivorId,
      absorbedId,
    ],
    queryFn: ({ signal }) =>
      api<ApercuFusion>(baseFusion(portee), {
        method: "POST",
        body: {
          survivor_id: survivorId,
          absorbed_id: absorbedId,
          dry_run: true,
        },
        signal,
      }),
    enabled:
      survivorId !== null && absorbedId !== null && survivorId !== absorbedId,
    gcTime: 0,
    retry: false,
  });
}

export function useFusionner(portee: PorteeFusion = "reseau") {
  const client = useQueryClient();
  // Le compte absorbé n'existe plus : les recherches et récapitulatifs en cache
  // le listeraient encore (et un clic dessus ne dirait que 404). On les jette.
  return useMutation({
    mutationFn: (v: { survivor_id: number; absorbed_id: number }) =>
      api<{ merged: true; message: string }>(baseFusion(portee), {
        method: "POST",
        body: { ...v, confirmed: true },
      }),
    onSuccess: () =>
      client.removeQueries({ queryKey: [cleFusion(portee), "people_merges"] }),
  });
}
