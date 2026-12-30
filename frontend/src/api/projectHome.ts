import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProject } from "./myProjects";

// GET /api/v1/my/projects/:id/home : la page d'accueil d'un projet, résolue
// dans le hub du projet (app/models/accueil_du_projet.rb).

export type PreviewRow = {
  id: number;
  title: string | null;
  detail?: string | null; // l'auteur d'un message
  type?: string; // le type d'un élément du coffre (Document, Upload, CloudLink, Vault)
  faites?: number; // une liste de tâches : faites sur total
  total?: number; // une liste de tâches, ou les cartes d'une colonne
  // A message row.
  author?: { id: number; name: string } | null;
  excerpt?: string | null; // plain text, one line
  comments_count?: number;
  read?: boolean; // false: « nouveau » for me
  created_at?: string;
  // A vault row.
  updated_at?: string;
  edited_by?: string | null;
  file_kind?: "pdf" | "image" | "file"; // uploads only
  items_count?: number; // folders only
};

// « Pour toi » on a Tâches card: my incomplete to-dos in that tool, soonest due first.
export type TodoForMe = { id: number; title: string | null; due_on: string | null };

export type HomeTool = {
  id: number;
  kind: string;
  name: string;
  description: string | null;
  racine: number | null;
  url: string | null;
  // Où mène la carte d'un outil Participants (page de la session ou écran de l'outil), null sans écran React.
  chemin?: string | null;
  apercu: PreviewRow[];
  for_me?: TodoForMe[]; // todoset only
};

export type ProjectHome = {
  projet: {
    id: number;
    name: string;
    hub_id: number;
    kind: string;
    pole: PoleProject | null;
    description: string | null;
    archived: boolean;
    read_only: boolean;
    access: "invite_only" | "all_access";
    demande_acces: string | null; // le mailto pré-rédigé du bandeau de lecture seule
    gerer?: boolean; // « Réglages du projet » s'ouvre (admin du projet ou du hub)
    // La barre permanente de la v1 : l'étoile du titre, les gestes du ··· (quitter, enregistrer comme modèle).
    etoile: boolean;
    membre: boolean;
    moi: number;
    peut_quitter: boolean;
    peut_modele: boolean;
    hq: boolean;
    // Le ··· de la v1 : le partage au réseau Nova, et pour un projet design les liens vers les outils déplacés.
    nova_partage?: boolean;
    design?: boolean;
    conception_url?: string | null;
    outils_anciens?: { nom: string; url: string }[];
  };
  // Le bouton « Chat » : offert par le hub, allumé ou non, ses salons (id du RECORDING, ouvert dans la Messagerie).
  chat: { offert: boolean; actif: boolean; peut_gerer: boolean; salons: { id: number; nom: string; non_lus: number }[] };
  outils: HomeTool[];
  mis_en_avant: { id: number; title: string | null; type: string }[];
  membres: { id: number; name: string }[];
};

export const projectHomeKey = (id: number) => ["project-home", id] as const;

export function useProjectHome(id: number) {
  return useQuery<ProjectHome>({
    queryKey: projectHomeKey(id),
    queryFn: ({ signal }) => api<{ project_home: ProjectHome }>(`/my/projects/${id}/home`, { signal }).then((r) => r.project_home),
    enabled: Number.isInteger(id) && id > 0,
  });
}

// Après chaque geste, l'accueil du projet et la liste des projets se relisent.
function useReread(id: number) {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["project-home", id] }),
      client.invalidateQueries({ queryKey: ["my-projects"] }),
      client.invalidateQueries({ queryKey: ["project-folders"] }),
    ]);
}

// L'étoile du titre : l'épingle personnelle, la même que celle de la liste des projets.
export function useProjectStar(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: (pinned: boolean) => api(`/projects/${id}/star`, { method: pinned ? "PATCH" : "DELETE", hubId }),
    onSettled: reread,
  });
}

// Le Chat du projet, allumé ou éteint (un réglage du projet : admins du projet et du hub).
export function useProjectChat(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: (enabled: boolean) => api(`/projects/${id}/chat`, { method: "PATCH", body: { enabled }, hubId }),
    onSuccess: reread,
  });
}

// « Enregistrer comme modèle » : une COPIE du projet, rangée dans les modèles du hub ; l'original ne bouge pas.
export function useSaveAsTemplate(id: number, hubId: number) {
  return useMutation({
    mutationFn: () => api<{ project: { id: number; name: string } }>(`/projects/${id}/template`, { method: "POST", hubId }).then((r) => r.project),
  });
}

// « Quitter ce projet » : me retirer de ses personnes.
export function useLeaveProject(id: number, hubId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (me: number) => api(`/projects/${id}/people/${me}`, { method: "DELETE", hubId }),
    onSuccess: () => {
      client.removeQueries({ queryKey: ["project-home", id] });
      return client.invalidateQueries({ queryKey: ["my-projects"] });
    },
  });
}

// « Partager au réseau Nova » (admin du hub) : POST, ou DELETE pour retirer le projet du réseau.
export function useProjectNova(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: (share: boolean) => api(`/projects/${id}/nova_sharing`, { method: share ? "POST" : "DELETE", hubId }),
    onSuccess: reread,
  });
}

// « Désarchiver » depuis la pastille « Archivé » : le projet redevient actif (un réglage du projet).
export function useUnarchiveProject(id: number, hubId: number) {
  const reread = useReread(id);
  return useMutation({
    mutationFn: () => api(`/projects/${id}`, { method: "PATCH", body: { status: "active" }, hubId }),
    onSuccess: reread,
  });
}
