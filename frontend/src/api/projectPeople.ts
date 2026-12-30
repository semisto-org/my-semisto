import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Les personnes du projet » : GET /api/v1/my/projects/:id/people
// (app/models/personnes_du_projet.rb). Les gestes passent par les portes de
// l'API, avec le hub du projet en X-Hub-Id :
//   · ajouter une personne du hub : POST /projects/:id/people (qui écrit le
//     projet) ; l'admin du hub passe par POST /projects/:id/invitations, qui
//     prévient par e-mail et invite aussi des adresses inconnues ;
//   · le rôle dans le projet : PATCH /my/hub/settings/projects/:id/members/:user_id/role ;
//   · retirer ou se retirer : DELETE /projects/:id/people/:user_id.

export type ProjectRole = "admin" | "member";
export type RemovalReason = "not_allowed" | "owner" | "last_member" | "last_project_admin" | "carried_by_groups";

export type ProjectMember = {
  id: number;
  name: string;
  email: string;
  role: ProjectRole;
  createur: boolean;
  moi: boolean;
  // Admin du HUB, dit à part du rôle dans le projet.
  admin_hub: boolean;
  // Ma sourdine (« Shhh ») sur cette personne ; toujours faux sur moi.
  sourdine: boolean;
  // Les groupes liés qui portent l'accès de cette personne.
  groupes: { id: number; name: string }[];
  retrait: RemovalReason | null;
};

export type HubGroup = {
  id: number;
  name: string;
  handle: string;
  lie: boolean;
  membres: number;
  // Combien de ses personnes sont dans le projet PAR ce groupe.
  derives_ici: number;
  apercu: string[];
};

export type ProjectPeople = {
  projet: { id: number; name: string; hub_id: number; access: "invite_only" | "all_access"; hq: boolean };
  membres: ProjectMember[];
  // Mes notifications pour ce projet ; null quand je n'en suis pas membre.
  mes_notifications: boolean | null;
  peut_ajouter: boolean;
  admin_du_hub: boolean;
  candidats: { id: number; name: string }[];
  admins_du_hub: { id: number; name: string }[];
  groupes_du_hub: HubGroup[];
  // Admin du hub : créer un groupe, le lier au projet, le délier.
  peut_gerer_groupes: boolean;
  // Admin du hub, jamais le QG : la bascule invitation / tout le hub.
  peut_changer_acces: boolean;
};

const key = (id: number) => ["project-people", id] as const;

export function useProjectPeople(id: number) {
  return useQuery<ProjectPeople>({
    queryKey: key(id),
    queryFn: ({ signal }) => api<{ project_people: ProjectPeople }>(`/my/projects/${id}/people`, { signal }).then((r) => r.project_people),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

function useReread(id: number) {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: key(id) }),
      client.invalidateQueries({ queryKey: ["project-home", id] }),
      client.invalidateQueries({ queryKey: ["my-projects"] }),
    ]);
}

export type Addition = { userIds: number[]; emails: string[]; role: "member" | "admin" };
export type AdditionResult = { ajoutes: number; refusees: string[] };

// L'admin du hub invite (un lot, e-mails compris) ; un membre ajoute une à une
// les personnes du hub qu'il a choisies, comme le bouton de la page projet v1.
export function useAddPeople(id: number, hubId: number, hubAdmin: boolean) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: async ({ userIds, emails, role }: Addition): Promise<AdditionResult> => {
      if (hubAdmin) {
        const r = await api<{ added: number[]; failed: string[] }>(`/projects/${id}/invitations`, {
          method: "POST",
          body: { user_ids: userIds, emails, role },
          hubId,
        });
        return { ajoutes: r.added.length, refusees: r.failed };
      }
      for (const userId of userIds) await api(`/projects/${id}/people`, { method: "POST", body: { user_id: userId }, hubId });
      return { ajoutes: userIds.length, refusees: [] };
    },
    onSettled: reread,
  });
}

export function useChangeRole(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: ({ userId, role }: { userId: number; role: ProjectRole }) =>
      api(`/my/hub/settings/projects/${id}/members/${userId}/role`, { method: "PATCH", body: { role }, hubId }),
    onSettled: reread,
  });
}

export function useRemovePerson(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: (userId: number) => api(`/projects/${id}/people/${userId}`, { method: "DELETE", hubId }),
    onSuccess: reread,
  });
}

// Couper ou rallumer MES notifications pour ce projet (PATCH /projects/:id/notifications).
export function useMyNotifications(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: (notify: boolean) =>
      api<{ notify: boolean }>(`/projects/${id}/notifications`, { method: "PATCH", body: { notify }, hubId }).then((r) => r.notify),
    onSettled: reread,
  });
}

// La bascule d'accès : geste de l'écran (PATCH /my/projects/:id/people/access).
export function useChangeAccess(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: (access: "invite_only" | "all_access") =>
      api(`/my/projects/${id}/people/access`, { method: "PATCH", body: { access }, hubId }),
    onSuccess: reread,
  });
}

// Créer un groupe du hub (POST /hub_settings/groups), puis le lier au projet
// (POST /projects/:id/groups) ou le délier (DELETE /projects/:id/groups/:group_id).
export function useCreateGroup(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: (name: string) => api<{ group: { id: number } }>("/hub_settings/groups", { method: "POST", body: { name }, hubId }),
    onSuccess: reread,
  });
}

export function useLinkGroup(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: ({ groupId, lier: link }: { groupId: number; lier: boolean }) =>
      link
        ? api(`/projects/${id}/groups`, { method: "POST", body: { group_id: groupId }, hubId })
        : api(`/projects/${id}/groups/${groupId}`, { method: "DELETE", hubId }),
    onSettled: reread,
  });
}

// « Shhh » : mettre une personne en sourdine, ou la réactiver (POST /mutes, DELETE /mutes/:user_id).
export function useMute(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: ({ userId, muet: muted }: { userId: number; muet: boolean }) =>
      muted ? api("/mutes", { method: "POST", body: { muted_id: userId }, hubId }) : api(`/mutes/${userId}`, { method: "DELETE", hubId }),
    onSettled: reread,
  });
}

// Sortir une personne d'un groupe du hub (v1 `remove_member_hub_settings_group_path`),
// admin du hub : DELETE /hub_settings/groups/:group_id/members/:user_id. Le serveur
// refuse (422 member_protected) quand un projet lié resterait sans humain.
export function useGroupExit(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: ({ groupId, userId }: { groupId: number; userId: number }) =>
      api(`/hub_settings/groups/${groupId}/members/${userId}`, { method: "DELETE", hubId }),
    onSettled: reread,
  });
}
