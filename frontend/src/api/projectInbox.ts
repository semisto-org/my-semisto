import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { FilDuRecording, Personne } from "./recordingThread";

// Les « Transferts d'e-mails » d'un projet (app/models/project_inbox.rb),
// résolus dans le hub du projet :
//   · GET /my/projects/:id/inboxes/:inboxId : l'adresse et la liste ;
//   · GET /my/projects/:id/inbox_forwards/:forwardId : un e-mail transféré, et
//     son fil (le lire le marque lu).
// Commenter, et répondre à l'expéditeur (kind « reply »), passent par la spine.

export type ProjetDuTransfert = { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };

export type LigneTransfert = {
  id: number;
  title: string;
  from: string | null;
  created_at: string;
  snippet: string;
  forwarded_by: string | null;
  comments_count: number;
};

export type BoiteDuProjet = {
  project: ProjetDuTransfert;
  inbox: { id: number; title: string; address: string };
  forwards: LigneTransfert[];
};

export type TransfertDuProjet = FilDuRecording & {
  project: ProjetDuTransfert;
  inbox: { id: number; title: string } | null;
  forward: {
    id: number;
    title: string;
    status: string;
    forwarded_by: Personne | null;
    from_name: string | null;
    from_email: string | null;
    created_at: string;
    body_html: string | null;
    attachments: { id: number; name: string; size: number; url: string }[];
  };
  can_reply: boolean;
};

export const lienDeLaBoite = (projectId: number, inboxId: number) => `/projects/${projectId}/inboxes/${inboxId}`;
export const lienDuTransfert = (projectId: number, forwardId: number) => `/projects/${projectId}/forwards/${forwardId}`;
export const projectInboxKey = (projectId: number, inboxId: number) => ["project-inbox", projectId, inboxId] as const;
export const projectForwardKey = (projectId: number, forwardId: number) => ["project-inbox-forward", projectId, forwardId] as const;

export function useBoiteDuProjet(projectId: number, inboxId: number) {
  return useQuery<BoiteDuProjet>({
    queryKey: projectInboxKey(projectId, inboxId),
    queryFn: ({ signal }) => api<{ project_inbox: BoiteDuProjet }>(`/my/projects/${projectId}/inboxes/${inboxId}`, { signal }).then((r) => r.project_inbox),
    enabled: projectId > 0 && inboxId > 0,
  });
}

export function useTransfertDuProjet(projectId: number, forwardId: number) {
  return useQuery<TransfertDuProjet>({
    queryKey: projectForwardKey(projectId, forwardId),
    queryFn: ({ signal }) =>
      api<{ project_inbox_forward: TransfertDuProjet }>(`/my/projects/${projectId}/inbox_forwards/${forwardId}`, { signal }).then((r) => r.project_inbox_forward),
    enabled: projectId > 0 && forwardId > 0,
  });
}
