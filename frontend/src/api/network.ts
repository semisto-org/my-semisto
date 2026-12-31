import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { meQueryKey } from "./me";

// « Prendre l'identité d'un utilisateur » (v1 /network/impersonations), superadmins
// seulement : les sessions en cours, la recherche d'une personne (une ligne par
// personne et par hub) et le journal. Démarrer et quitter restent des gestes du
// serveur : il bascule les cookies de session de ce navigateur, puis l'écran
// recharge l'adresse qu'il rend (`redirect`).

export type JournalPerson = { id: number; name: string };
export type OpenSession = {
  id: number;
  superadmin: JournalPerson;
  target: JournalPerson;
  hub: { id: number; name: string };
  started_at: string;
  stale: boolean;
};
export type PastSession = Omit<OpenSession, "stale"> & { ended_at: string; target_role: string | null; target_role_label: string | null };
export type Candidate = {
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
export type MemberSpaceCandidate = { member_id: number; name: string; email: string | null; hubs: { id: number; name: string }[]; role_label: string };
export type TakenIdentity = {
  open: OpenSession[];
  query: string;
  results: Candidate[];
  truncated: boolean;
  results_max: number;
  portal_results: MemberSpaceCandidate[];
  portal_truncated: boolean;
  journal: PastSession[];
};

export type Redirect = { redirect: string; message: string };

export function useTakenIdentity(q: string) {
  return useQuery<TakenIdentity>({
    queryKey: ["network", "impersonations", q],
    queryFn: ({ signal }) =>
      api<{ impersonations: TakenIdentity }>(`/network/impersonations${q ? `?q=${encodeURIComponent(q)}` : ""}`, { signal }).then((r) => r.impersonations),
    placeholderData: keepPreviousData,
  });
}

export function useStartImpersonation() {
  return useMutation({
    mutationFn: (v: { user_id: number; hub_id: number }) => api<Redirect>("/network/impersonations", { method: "POST", body: v }),
  });
}

// L'adresse rendue est la connexion du portail par un jeton d'impersonation de 5 minutes.
export function useOpenMemberSpace() {
  return useMutation({
    mutationFn: (v: { member_id: number }) => api<{ redirect: string }>("/network/impersonations/member_portal", { method: "POST", body: v }),
  });
}

export function useLeaveImpersonation() {
  return useMutation({ mutationFn: () => api<Redirect>("/impersonation", { method: "DELETE" }) });
}

// Replier / déplier le bandeau : le même état de session que la v1.
export function useToggleBanner() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ collapsed: boolean }>("/impersonation/banner", { method: "PATCH" }),
    onSuccess: () => client.invalidateQueries({ queryKey: meQueryKey }),
  });
}

// « Fusionner des personnes » (v1 /adminland/people_merges, #549). Deux portées :
//   · `reseau` : les superadmins, toutes les personnes de tous les hubs (`/network/people_merges`) ;
//   · `hub` : les admins du hub, les humains de CE hub (`/adminland/people_merges`), un compte présent dans un
//     autre hub exigeant un superadmin (`out_of_reach`).
// Geste d'écran côté réseau, refusé pendant une prise d'identité. DÉFINITIF : le récapitulatif chiffré
// (`dry_run`) précède toujours la fusion, que l'écran confirme.
export type MergeReach = "reseau" | "hub";
const baseMerge = (reach: MergeReach) => (reach === "hub" ? "/adminland/people_merges" : "/network/people_merges");
const mergeKey = (reach: MergeReach) => (reach === "hub" ? "hub_people_merges" : "network");

export type MergeablePerson = {
  id: number;
  name: string;
  display_name: string;
  email: string | null;
  hubs: { id: number; name: string }[];
  // Portée `hub` : le compte est aussi dans un autre hub, seul un superadmin le fusionne.
  out_of_reach?: boolean;
};
export type MergeSearch = { query: string; results: MergeablePerson[]; truncated: boolean; results_max: number };
export type RecapMerge = {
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
export type MergePreview = { preview: RecapMerge; survivor: MergeablePerson; absorbed: MergeablePerson & { alias_email: string } };

export function useMergeSearch(q: string, reach: MergeReach = "reseau") {
  return useQuery<MergeSearch>({
    queryKey: [mergeKey(reach), "people_merges", "search", q],
    queryFn: ({ signal }) => api<{ people_merges: MergeSearch }>(`${baseMerge(reach)}?q=${encodeURIComponent(q)}`, { signal }).then((r) => r.people_merges),
    enabled: q.length >= 2,
    placeholderData: keepPreviousData,
  });
}

// Les deux comptes déjà choisis par la page v1 (`survivor_id`, `absorbed_id`), relus DANS le hub : un id inconnu
// ou d'un autre hub ne revient pas.
export function usePreselectedMergePeople(ids: number[]) {
  return useQuery<MergeablePerson[]>({
    queryKey: ["hub_people_merges", "ids", ids.join(",")],
    queryFn: ({ signal }) =>
      api<{ people_merges: MergeSearch }>(`/adminland/people_merges?ids=${ids.join(",")}`, { signal }).then((r) => r.people_merges.results),
    enabled: ids.length > 0,
    retry: false,
  });
}

export function useMergePreview(survivorId: number | null, absorbedId: number | null, reach: MergeReach = "reseau") {
  return useQuery<MergePreview>({
    queryKey: [mergeKey(reach), "people_merges", "preview", survivorId, absorbedId],
    queryFn: ({ signal }) =>
      api<MergePreview>(baseMerge(reach), { method: "POST", body: { survivor_id: survivorId, absorbed_id: absorbedId, dry_run: true }, signal }),
    enabled: survivorId !== null && absorbedId !== null && survivorId !== absorbedId,
    gcTime: 0,
    retry: false,
  });
}

export function useMerge(reach: MergeReach = "reseau") {
  const client = useQueryClient();
  // Le compte absorbé n'existe plus : les recherches et récapitulatifs en cache
  // le listeraient encore (et un clic dessus ne dirait que 404). On les jette.
  return useMutation({
    mutationFn: (v: { survivor_id: number; absorbed_id: number }) =>
      api<{ merged: true; message: string }>(baseMerge(reach), { method: "POST", body: { ...v, confirmed: true } }),
    onSuccess: () => client.removeQueries({ queryKey: [mergeKey(reach), "people_merges"] }),
  });
}
