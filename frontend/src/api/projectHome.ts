import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { PoleProjet } from "./myProjects";

// GET /api/v1/my/projects/:id/home : la page d'accueil d'un projet, résolue
// dans le hub du projet (app/models/accueil_du_projet.rb).

export type LigneApercu = {
  id: number;
  title: string | null;
  detail?: string | null; // l'auteur d'un message
  type?: string; // le type d'un élément du coffre (Document, Upload, CloudLink, Vault)
  faites?: number; // une liste de tâches : faites sur total
  total?: number; // une liste de tâches, ou les cartes d'une colonne
};

export type OutilAccueil = {
  id: number;
  kind: string;
  name: string;
  description: string | null;
  racine: number | null;
  url: string | null;
  apercu: LigneApercu[];
};

export type AccueilDuProjet = {
  projet: {
    id: number;
    name: string;
    hub_id: number;
    kind: string;
    pole: PoleProjet | null;
    description: string | null;
    archived: boolean;
    read_only: boolean;
    access: "invite_only" | "all_access";
    demande_acces: string | null; // le mailto pré-rédigé du bandeau de lecture seule
    gerer?: boolean; // « Réglages du projet » s'ouvre (admin du projet ou du hub)
  };
  outils: OutilAccueil[];
  mis_en_avant: { id: number; title: string | null; type: string }[];
  membres: { id: number; name: string }[];
};

export function useAccueilDuProjet(id: number) {
  return useQuery<AccueilDuProjet>({
    queryKey: ["project-home", id],
    queryFn: ({ signal }) => api<{ project_home: AccueilDuProjet }>(`/my/projects/${id}/home`, { signal }).then((r) => r.project_home),
    enabled: Number.isInteger(id) && id > 0,
  });
}
