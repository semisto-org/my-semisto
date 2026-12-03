import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les Réglages du hub (C5) : la lecture de chaque écran (GET /my/hub/reglages/…)
// et ses gestes. Ceux qui existaient déjà passent par /hub_settings (rôle,
// retirer, inviter, « dans quels projets ? », retirer l'avatar, groupes) ; les
// autres par /my/hub/reglages (lentilles, avatar, lien de connexion). Admins du
// hub seulement. Les types suivent les entrées OpenAPI.

export type EntreeReglages = { cle: string; libelle: string; url: string };
export type GroupeReglages = { cle: string; libelle: string; entrees: EntreeReglages[] };
export type CadreReglages = { hub: { id: number; nom: string }; navigation: GroupeReglages[] };

export type Personne = {
  membership_id: number;
  user_id: number;
  nom: string;
  email: string;
  role: "admin" | "member";
  seul_admin: boolean;
  moi: boolean;
  avatar_url: string | null;
  vu: string;
  lentilles: string[];
};

export type Lentille = { cle: string; libelle: string };
export type Projet = { id: number; nom: string };

export type ReglagesPersonnes = CadreReglages & {
  personnes: Personne[];
  lentilles: Lentille[];
  projets: Projet[];
  periode_calme: boolean;
};

export type PersonneCourte = { user_id: number; nom: string; email: string };
export type Groupe = { id: number; nom: string; handle: string; membres: PersonneCourte[]; projets: Projet[] };
export type ReglagesGroupes = CadreReglages & { groupes: Groupe[]; personnes: PersonneCourte[] };

const CLE = ["hub-reglages"] as const;

export function useReglagesPersonnes(enabled = true) {
  return useQuery({
    queryKey: [...CLE, "personnes"],
    queryFn: ({ signal }) => api<{ hub_reglages_personnes: ReglagesPersonnes }>("/my/hub/reglages/personnes", { signal }).then((r) => r.hub_reglages_personnes),
    enabled,
  });
}

export function useReglagesGroupes(enabled = true) {
  return useQuery({
    queryKey: [...CLE, "groupes"],
    queryFn: ({ signal }) => api<{ hub_reglages_groupes: ReglagesGroupes }>("/my/hub/reglages/groupes", { signal }).then((r) => r.hub_reglages_groupes),
    enabled,
  });
}

// Tout geste relit les deux écrans (un groupe montre les personnes du hub) et,
// pour un rôle ou une lentille, `me` (on peut toucher à ses propres droits).
function useEcriture<V, R>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: [...CLE] }), client.invalidateQueries({ queryKey: ["me"] })]),
  });
}

export const useChangerRole = () =>
  useEcriture<{ id: number; role: "admin" | "member" }, unknown>(({ id, role }) => api(`/hub_settings/people/${id}/role`, { method: "PATCH", body: { role } }));

export const useRetirerPersonne = () => useEcriture<number, unknown>((id) => api(`/hub_settings/people/${id}`, { method: "DELETE" }));

export const useBasculerLentille = () =>
  useEcriture<{ id: number; lentille: string; accorder: boolean }, unknown>(({ id, lentille, accorder }) =>
    accorder
      ? api(`/my/hub/reglages/personnes/${id}/lentilles`, { method: "POST", body: { lentille } })
      : api(`/my/hub/reglages/personnes/${id}/lentilles/${encodeURIComponent(lentille)}`, { method: "DELETE" }),
  );

export const usePoserAvatar = () =>
  useEcriture<{ id: number; signedId: string }, unknown>(({ id, signedId }) => api(`/my/hub/reglages/personnes/${id}/avatar`, { method: "PUT", body: { avatar: signedId } }));

export const useRetirerAvatar = () => useEcriture<number, unknown>((id) => api(`/hub_settings/people/${id}/avatar`, { method: "DELETE" }));

export function useLienConnexion() {
  return useMutation({
    mutationFn: (id: number) => api<{ envoye_a: string }>(`/my/hub/reglages/personnes/${id}/lien-connexion`, { method: "POST" }),
  });
}

export type Invite = { first_name: string; last_name: string; email_address: string };
export type ResultatInvitation = { invited: { id: number; name: string }[]; added: { id: number; name: string }[] };

export const useInviter = () =>
  useEcriture<{ invitees: Invite[]; role: "admin" | "member"; note: string }, ResultatInvitation>((v) => api("/hub_settings/people", { method: "POST", body: v }));

export const useAffecter = () =>
  useEcriture<{ user_ids: number[]; project_ids: number[] }, { user_ids: number[]; project_ids: number[] }>((v) =>
    api("/hub_settings/invitation_assignments", { method: "POST", body: v }),
  );

export const useCreerGroupe = () => useEcriture<string, { group: { id: number } }>((name) => api("/hub_settings/groups", { method: "POST", body: { name } }));

export const useRenommerGroupe = () =>
  useEcriture<{ id: number; name: string }, unknown>(({ id, name }) => api(`/hub_settings/groups/${id}`, { method: "PATCH", body: { name } }));

export const useSupprimerGroupe = () => useEcriture<number, unknown>((id) => api(`/hub_settings/groups/${id}`, { method: "DELETE" }));

export const useAjouterMembres = () =>
  useEcriture<{ id: number; user_ids: number[] }, { added: number[]; unknown: unknown[] }>(({ id, user_ids }) =>
    api(`/hub_settings/groups/${id}/members`, { method: "POST", body: { user_ids } }),
  );

export const useRetirerMembre = () =>
  useEcriture<{ id: number; userId: number }, unknown>(({ id, userId }) => api(`/hub_settings/groups/${id}/members/${userId}`, { method: "DELETE" }));
