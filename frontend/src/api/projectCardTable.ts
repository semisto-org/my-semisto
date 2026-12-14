import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import type { FilDuRecording } from "./recordingThread";

// Le tableau de cartes d'un projet : GET /api/v1/my/projects/:id/card_tables/:id,
// la page d'une colonne et celle d'une carte (app/models/tableau_de_cartes_du_projet.rb).
// Les gestes passent par les portes existantes, avec le hub du projet en X-Hub-Id :
//   · colonnes : POST /card_tables/:id/columns, PATCH|DELETE /card_columns/:id,
//     POST /card_columns/:id/archive, PATCH /card_tables/:id/columns/reorder ;
//   · cartes : POST /card_columns/:id/cards, PATCH /cards/:id, DELETE /recordings/:id ;
//   · déplacer : PATCH /recordings/:id/column { card_column_id, on_hold, position } ;
//   · sous-tâches : POST /recordings/:id/subtasks, PATCH /todos/:id, DELETE ;
//   · suivre une colonne : POST|DELETE /recordings/:id/subscription.
// Seul le repli d'une colonne (état personnel) a sa porte propre.

export type Personne = { id: number | null; name: string };

export type ProjetDuTableau = { id: number; name: string; hub_id: number; archived: boolean; read_only: boolean; writable: boolean };

export type CarteResume = {
  id: number;
  title: string;
  due_on: string | null;
  on_hold: boolean;
  completed_at: string | null;
  sous_taches: { total: number; done: number } | null;
  assignees: Personne[];
  auteur?: Personne | null;
  // Page de colonne seulement : le jour d'achèvement (completed_at, sinon la dernière mise à jour).
  termine_le?: string;
};

export type KindDeColonne = "triage" | "normal" | "not_now" | "done";

export type Colonne = {
  id: number;
  kind: KindDeColonne;
  name: string;
  title: string;
  color: string | null;
  on_hold_enabled: boolean;
  renamable: boolean;
  removable: boolean;
  holdable: boolean;
  collapsible: boolean;
  collapsed: boolean;
  guetteurs: Personne[];
  guette: boolean;
  cartes: CarteResume[];
};

// Une colonne rangée, avec ses cartes : « Rouvrir » les ramène ensemble.
export type ColonneArchivee = { id: number; name: string; color: string | null; archived_at: string | null; cartes: number };

export type TableauDeCartes = {
  date: string;
  projet: ProjetDuTableau;
  tableau: { id: number; title: string };
  colonnes: Colonne[];
  archivees: number;
  colonnes_archivees: ColonneArchivee[];
  couleurs: string[];
  personnes: { id: number | null; name: string }[];
};

export type PageDeColonne = FilDuRecording & {
  date: string;
  projet: ProjetDuTableau;
  tableau: { id: number; title: string };
  colonne: Colonne;
};

export type SousTache = { id: number; title: string; completed: boolean; due_on: string | null; assignees: Personne[] };

export type PageDeCarte = FilDuRecording & {
  date: string;
  projet: ProjetDuTableau;
  tableau: { id: number; title: string };
  colonne: { id: number; name: string };
  carte: {
    id: number;
    title: string;
    status: string;
    due_on: string | null;
    on_hold: boolean;
    done: boolean;
    completed_at: string | null;
    auteur: Personne | null;
    created_at: string;
    assignees: Personne[];
    content_html: string | null;
    content_editable: boolean;
    content_source_html: string | null;
  };
  destinations: { value: string; label: string }[];
  position: string;
  sous_taches: SousTache[];
  evenements: { id: number; auteur: Personne | null; created_at: string; action: string; colonne: string | null }[];
  personnes: { id: number | null; name: string }[];
};

// Tout ce que le projet sait de son tableau vit sous cette racine : un geste
// recharge d'un coup le tableau, les pages de colonne et de carte.
export const cartesDuProjetKey = (projetId: number | string) => ["project-card-table", String(projetId)] as const;
export const tableauKey = (projetId: number | string, id: number | string) => [...cartesDuProjetKey(projetId), "tableau", String(id)] as const;
export const colonneKey = (projetId: number | string, id: number | string) => [...cartesDuProjetKey(projetId), "colonne", String(id)] as const;
export const carteKey = (projetId: number | string, id: number | string) => [...cartesDuProjetKey(projetId), "carte", String(id)] as const;

const valide = (...n: string[]) => n.every((x) => /^[1-9]\d*$/.test(x));

export function useTableauDeCartes(projetId: string, id: string) {
  return useQuery({
    queryKey: tableauKey(projetId, id),
    queryFn: ({ signal }) => api<{ project_card_table: TableauDeCartes }>(`/my/projects/${projetId}/card_tables/${id}`, { signal }).then((r) => r.project_card_table),
    enabled: valide(projetId, id),
  });
}

export function usePageDeColonne(projetId: string, id: string) {
  return useQuery({
    queryKey: colonneKey(projetId, id),
    queryFn: ({ signal }) => api<{ project_card_column: PageDeColonne }>(`/my/projects/${projetId}/card_columns/${id}`, { signal }).then((r) => r.project_card_column),
    enabled: valide(projetId, id),
  });
}

export function usePageDeCarte(projetId: string, id: string) {
  return useQuery({
    queryKey: carteKey(projetId, id),
    queryFn: ({ signal }) => api<{ project_card: PageDeCarte }>(`/my/projects/${projetId}/cards/${id}`, { signal }).then((r) => r.project_card),
    enabled: valide(projetId, id),
  });
}

// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que l'écran soit à jour : le focus se pose alors sur du contenu frais.
export function useGesteDeCartes<V, R = unknown>(projetId: string | number, appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: homeQueryKey });
      return client.invalidateQueries({ queryKey: cartesDuProjetKey(projetId) });
    },
  });
}

export type Reglages = { title?: string; color?: string | null; on_hold_enabled?: boolean };

export const useAjouterColonne = (p: string, tableauId: number) =>
  useGesteDeCartes(p, (a: { hubId: number; title: string }) =>
    api(`/card_tables/${tableauId}/columns`, { method: "POST", body: { title: a.title }, hubId: a.hubId }),
  );

export const useRegler = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number; reglages: Reglages }) =>
    api(`/card_columns/${a.id}`, { method: "PATCH", body: a.reglages, hubId: a.hubId }),
  );

export const useArchiverColonne = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number }) => api(`/card_columns/${a.id}/archive`, { method: "POST", hubId: a.hubId }));

// Rouvrir une colonne archivée : elle revient avec ses cartes (`Recording#restore_with_children!`).
export const useRouvrirColonne = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number }) => api(`/recordings/${a.id}/restore`, { method: "POST", hubId: a.hubId }));

export const useJeterColonne = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number }) => api(`/card_columns/${a.id}`, { method: "DELETE", hubId: a.hubId }));

export const useOrdonnerColonnes = (p: string, tableauId: number) =>
  useGesteDeCartes(p, (a: { hubId: number; ids: number[] }) =>
    api(`/card_tables/${tableauId}/columns/reorder`, { method: "PATCH", body: { order: a.ids.map((id, position) => ({ id, position })) }, hubId: a.hubId }),
  );

export const useReplier = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number }) => api<{ collapsed: boolean }>(`/my/projects/${p}/card_columns/${a.id}/collapse`, { method: "POST", hubId: a.hubId }));

export const useGuetter = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number; guetter: boolean }) =>
    api(`/recordings/${a.id}/subscription`, { method: a.guetter ? "POST" : "DELETE", hubId: a.hubId }),
  );

export type Destination = { colonneId: number; enAttente: boolean; position?: number };

// « <id> » ou « <id>:hold », la valeur de la liste « Déplacer vers » de la v1.
export const lireDestination = (valeur: string): Destination => {
  const [id, hold] = valeur.split(":");
  return { colonneId: Number(id), enAttente: hold === "hold" };
};

export const useDeplacer = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; carteId: number } & Destination) =>
    api(`/recordings/${a.carteId}/column`, {
      method: "PATCH",
      body: { card_column_id: a.colonneId, on_hold: a.enAttente, ...(a.position === undefined ? {} : { position: a.position }) },
      hubId: a.hubId,
    }),
  );

export type NouvelleCarte = {
  title: string;
  due_on?: string;
  content?: string;
  assignee_ids?: number[];
  subtasks?: { title: string; due_on?: string; assignee_ids?: number[] }[];
};

export const useAjouterCarte = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; colonneId: number; carte: NouvelleCarte }) =>
    api<{ recording: { id: number } }>(`/card_columns/${a.colonneId}/cards`, { method: "POST", body: a.carte, hubId: a.hubId }),
  );

export type ChampsDeCarte = { title?: string; due_on?: string; content?: string; assignee_ids?: number[] };

export const useCorrigerCarte = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number; champs: ChampsDeCarte }) =>
    api(`/cards/${a.id}`, { method: "PATCH", body: a.champs, hubId: a.hubId }),
  );

export const useAjouterSousTache = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; carteId: number; title: string; due_on?: string; assignee_ids?: number[] }) =>
    api(`/recordings/${a.carteId}/subtasks`, {
      method: "POST",
      body: { title: a.title, ...(a.due_on ? { due_on: a.due_on } : {}), ...(a.assignee_ids?.length ? { assignee_ids: a.assignee_ids } : {}) },
      hubId: a.hubId,
    }),
  );

// Corriger une étape en place : titre, échéance (vide = retirée) et assignés, par la porte des tâches.
export const useCorrigerSousTache = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number; title: string; due_on: string; assignee_ids: number[] }) =>
    api(`/todos/${a.id}`, { method: "PATCH", body: { title: a.title, due_on: a.due_on, assignee_ids: a.assignee_ids }, hubId: a.hubId }),
  );

// L'ordre COMPLET des étapes d'une carte, écrit d'un coup.
export const useOrdonnerSousTaches = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; carteId: number; ids: number[] }) =>
    api(`/recordings/${a.carteId}/subtasks/reorder`, { method: "PATCH", body: { order: a.ids.map((id, position) => ({ id, position })) }, hubId: a.hubId }),
  );

export const useCocherSousTache = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number; completed: boolean }) =>
    api(`/todos/${a.id}`, { method: "PATCH", body: { completed: a.completed }, hubId: a.hubId }),
  );

export const useRetirerSousTache = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; carteId: number; id: number }) =>
    api(`/recordings/${a.carteId}/subtasks/${a.id}`, { method: "DELETE", hubId: a.hubId }),
  );

export const useJeterCarte = (p: string) =>
  useGesteDeCartes(p, (a: { hubId: number; id: number }) => api(`/recordings/${a.id}`, { method: "DELETE", hubId: a.hubId }));
