import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Réglages du projet » : GET /api/v1/my/projects/:id/settings
// (app/models/reglages_du_projet.rb), pour les admins du projet et du hub.
// Les gestes passent par les portes de l'API, avec le hub du projet en
// X-Hub-Id : PATCH /projects/:id, PATCH /projects/:id/tools/:tool_id,
// POST /projects/:id/trash.

export type AccesProjet = "invite_only" | "all_access";

export type Outil = {
  id: number;
  kind: string;
  name: string;
  enabled: boolean;
  custom_name: string;
  default_name: string;
  url: string | null;
  removable: boolean;
};

export type ReglagesDuProjet = {
  projet: {
    id: number;
    name: string;
    hub_id: number;
    kind: string;
    access: AccesProjet;
    hq: boolean;
    archived: boolean;
    description_editable: boolean;
    description_html: string | null;
    starts_on: string | null;
    ends_on: string | null;
    nova_watch: boolean;
    pole_id: number | null;
  };
  poles: { id: number; label: string }[];
  outils: Outil[];
  // Les outils qu'on peut encore ajouter : messages, tâches, documents (un
  // seul chacun) et les liens externes (autant qu'on veut).
  ajoutables: { kind: string; label: string; url_required: boolean }[];
  peut_archiver: boolean;
  peut_jeter: boolean;
  corbeille_jours: number;
};

const cle = (id: number) => ["project-settings", id] as const;

export function useReglagesDuProjet(id: number) {
  return useQuery<ReglagesDuProjet>({
    queryKey: cle(id),
    queryFn: ({ signal }) => api<{ project_settings: ReglagesDuProjet }>(`/my/projects/${id}/settings`, { signal }).then((r) => r.project_settings),
    enabled: Number.isInteger(id) && id > 0,
    retry: false,
  });
}

// Après chaque geste, l'écran, l'accueil du projet et la liste des projets se relisent.
function useRelire(id: number) {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: cle(id) }),
      client.invalidateQueries({ queryKey: ["project-home", id] }),
      client.invalidateQueries({ queryKey: ["my-projects"] }),
    ]);
}

export type ChampsProjet = {
  name?: string;
  description?: string;
  access?: AccesProjet;
  status?: "active" | "archived";
  starts_on?: string;
  ends_on?: string;
  nova_watch?: boolean;
  pole_id?: number | null;
};

export function useModifierProjet(id: number, hubId: number) {
  const relire = useRelire(id);
  return useMutation({
    mutationFn: (champs: ChampsProjet) => api(`/projects/${id}`, { method: "PATCH", body: champs, hubId }),
    onSuccess: relire,
  });
}

export function useAfficherOutil(id: number, hubId: number) {
  const relire = useRelire(id);
  return useMutation({
    mutationFn: ({ outilId, enabled }: { outilId: number; enabled: boolean }) =>
      api(`/projects/${id}/tools/${outilId}`, { method: "PATCH", body: { enabled }, hubId }),
    onSuccess: relire,
  });
}

// Renommer un onglet (un nom vidé retombe sur le nom du hub) ou changer l'adresse d'un lien.
export function useRenommerOutil(id: number, hubId: number) {
  const relire = useRelire(id);
  return useMutation({
    mutationFn: ({ outilId, name, url }: { outilId: number; name: string; url?: string }) =>
      api(`/projects/${id}/tools/${outilId}`, { method: "PATCH", body: url === undefined ? { name } : { name, url }, hubId }),
    onSuccess: relire,
  });
}

// L'ordre des onglets : tous les outils du projet, dans l'ordre voulu.
export function useOrdonnerOutils(id: number, hubId: number) {
  const relire = useRelire(id);
  return useMutation({
    mutationFn: (ids: number[]) =>
      api(`/projects/${id}/tools/reorder`, {
        method: "PATCH",
        body: { order: ids.map((outilId, position) => ({ id: outilId, column: 0, position })) },
        hubId,
      }),
    onSuccess: relire,
  });
}

export function useAjouterOutil(id: number, hubId: number) {
  const relire = useRelire(id);
  return useMutation({
    mutationFn: (corps: { kind: string; name?: string; url?: string }) => api(`/projects/${id}/tools`, { method: "POST", body: corps, hubId }),
    onSuccess: relire,
  });
}

export function useRetirerOutil(id: number, hubId: number) {
  const relire = useRelire(id);
  return useMutation({
    mutationFn: (outilId: number) => api(`/projects/${id}/tools/${outilId}`, { method: "DELETE", hubId }),
    onSuccess: relire,
  });
}

export function useJeterProjet(id: number, hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/projects/${id}/trash`, { method: "POST", hubId }),
    onSuccess: () => {
      client.removeQueries({ queryKey: cle(id) });
      client.removeQueries({ queryKey: ["project-home", id] });
      return client.invalidateQueries({ queryKey: ["my-projects"] });
    },
  });
}
