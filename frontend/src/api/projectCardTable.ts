import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import type { RecordingThread } from "./recordingThread";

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

export type Person = { id: number | null; name: string };

export type TableProject = { id: number; name: string; hub_id: number; archived: boolean; read_only: boolean; writable: boolean };

export type SummaryCard = {
  id: number;
  title: string;
  due_on: string | null;
  on_hold: boolean;
  completed_at: string | null;
  sous_taches: { total: number; done: number } | null;
  assignees: Person[];
  auteur?: Person | null;
  // Page de colonne seulement : le jour d'achèvement (completed_at, sinon la dernière mise à jour).
  termine_le?: string;
};

export type ColumnKind = "triage" | "normal" | "not_now" | "done";

export type Column = {
  id: number;
  kind: ColumnKind;
  name: string;
  title: string;
  color: string | null;
  on_hold_enabled: boolean;
  renamable: boolean;
  removable: boolean;
  holdable: boolean;
  collapsible: boolean;
  collapsed: boolean;
  guetteurs: Person[];
  guette: boolean;
  cartes: SummaryCard[];
};

// Une colonne rangée, avec ses cartes : « Rouvrir » les ramène ensemble.
export type ArchivedColumn = { id: number; name: string; color: string | null; archived_at: string | null; cartes: number };

export type CardTable = {
  date: string;
  projet: TableProject;
  tableau: { id: number; title: string };
  colonnes: Column[];
  archivees: number;
  colonnes_archivees: ArchivedColumn[];
  couleurs: string[];
  personnes: { id: number | null; name: string }[];
};

export type ColumnPage = RecordingThread & {
  date: string;
  projet: TableProject;
  tableau: { id: number; title: string };
  colonne: Column;
};

export type Subtask = { id: number; title: string; completed: boolean; due_on: string | null; assignees: Person[] };

export type CardPage = RecordingThread & {
  date: string;
  projet: TableProject;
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
    auteur: Person | null;
    created_at: string;
    assignees: Person[];
    content_html: string | null;
    content_editable: boolean;
    content_source_html: string | null;
  };
  destinations: { value: string; label: string }[];
  position: string;
  sous_taches: Subtask[];
  evenements: { id: number; auteur: Person | null; created_at: string; action: string; colonne: string | null }[];
  personnes: { id: number | null; name: string }[];
};

// Tout ce que le projet sait de son tableau vit sous cette racine : un geste
// recharge d'un coup le tableau, les pages de colonne et de carte.
export const projectKeyCards = (projectId: number | string) => ["project-card-table", String(projectId)] as const;
export const tableKey = (projectId: number | string, id: number | string) => [...projectKeyCards(projectId), "tableau", String(id)] as const;
export const columnKey = (projectId: number | string, id: number | string) => [...projectKeyCards(projectId), "colonne", String(id)] as const;
export const cardKey = (projectId: number | string, id: number | string) => [...projectKeyCards(projectId), "carte", String(id)] as const;

const valid = (...n: string[]) => n.every((x) => /^[1-9]\d*$/.test(x));

export function useCardTable(projectId: string, id: string) {
  return useQuery({
    queryKey: tableKey(projectId, id),
    queryFn: ({ signal }) => api<{ project_card_table: CardTable }>(`/my/projects/${projectId}/card_tables/${id}`, { signal }).then((r) => r.project_card_table),
    enabled: valid(projectId, id),
  });
}

export function useColumnPage(projectId: string, id: string) {
  return useQuery({
    queryKey: columnKey(projectId, id),
    queryFn: ({ signal }) => api<{ project_card_column: ColumnPage }>(`/my/projects/${projectId}/card_columns/${id}`, { signal }).then((r) => r.project_card_column),
    enabled: valid(projectId, id),
  });
}

export function useCardPage(projectId: string, id: string) {
  return useQuery({
    queryKey: cardKey(projectId, id),
    queryFn: ({ signal }) => api<{ project_card: CardPage }>(`/my/projects/${projectId}/cards/${id}`, { signal }).then((r) => r.project_card),
    enabled: valid(projectId, id),
  });
}

// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que l'écran soit à jour : le focus se pose alors sur du contenu frais.
export function useCardAction<V, R = unknown>(projectId: string | number, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: homeQueryKey });
      return client.invalidateQueries({ queryKey: projectKeyCards(projectId) });
    },
  });
}

export type Settings = { title?: string; color?: string | null; on_hold_enabled?: boolean };

export const useAddColumn = (p: string, tableId: number) =>
  useCardAction(p, (a: { hubId: number; title: string }) =>
    api(`/card_tables/${tableId}/columns`, { method: "POST", body: { title: a.title }, hubId: a.hubId }),
  );

export const useSettle = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number; reglages: Settings }) =>
    api(`/card_columns/${a.id}`, { method: "PATCH", body: a.reglages, hubId: a.hubId }),
  );

export const useArchiveColumn = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number }) => api(`/card_columns/${a.id}/archive`, { method: "POST", hubId: a.hubId }));

// Rouvrir une colonne archivée : elle revient avec ses cartes (`Recording#restore_with_children!`).
export const useReopenColumn = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number }) => api(`/recordings/${a.id}/restore`, { method: "POST", hubId: a.hubId }));

export const useDiscardColumn = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number }) => api(`/card_columns/${a.id}`, { method: "DELETE", hubId: a.hubId }));

export const useOrderColumns = (p: string, tableId: number) =>
  useCardAction(p, (a: { hubId: number; ids: number[] }) =>
    api(`/card_tables/${tableId}/columns/reorder`, { method: "PATCH", body: { order: a.ids.map((id, position) => ({ id, position })) }, hubId: a.hubId }),
  );

export const useFold = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number }) => api<{ collapsed: boolean }>(`/my/projects/${p}/card_columns/${a.id}/collapse`, { method: "POST", hubId: a.hubId }));

export const useWatch = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number; guetter: boolean }) =>
    api(`/recordings/${a.id}/subscription`, { method: a.guetter ? "POST" : "DELETE", hubId: a.hubId }),
  );

export type Destination = { colonneId: number; enAttente: boolean; position?: number };

// « <id> » ou « <id>:hold », la valeur de la liste « Déplacer vers » de la v1.
export const readDestination = (value: string): Destination => {
  const [id, hold] = value.split(":");
  return { colonneId: Number(id), enAttente: hold === "hold" };
};

export const useMove = (p: string) =>
  useCardAction(p, (a: { hubId: number; carteId: number } & Destination) =>
    api(`/recordings/${a.carteId}/column`, {
      method: "PATCH",
      body: { card_column_id: a.colonneId, on_hold: a.enAttente, ...(a.position === undefined ? {} : { position: a.position }) },
      hubId: a.hubId,
    }),
  );

export type NewCard = {
  title: string;
  due_on?: string;
  content?: string;
  assignee_ids?: number[];
  subtasks?: { title: string; due_on?: string; assignee_ids?: number[] }[];
};

export const useAddCard = (p: string) =>
  useCardAction(p, (a: { hubId: number; colonneId: number; carte: NewCard }) =>
    api<{ recording: { id: number } }>(`/card_columns/${a.colonneId}/cards`, { method: "POST", body: a.carte, hubId: a.hubId }),
  );

export type CardFields = { title?: string; due_on?: string; content?: string; assignee_ids?: number[] };

export const useCorrectCard = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number; champs: CardFields }) =>
    api(`/cards/${a.id}`, { method: "PATCH", body: a.champs, hubId: a.hubId }),
  );

export const useAddSubtask = (p: string) =>
  useCardAction(p, (a: { hubId: number; carteId: number; title: string; due_on?: string; assignee_ids?: number[] }) =>
    api(`/recordings/${a.carteId}/subtasks`, {
      method: "POST",
      body: { title: a.title, ...(a.due_on ? { due_on: a.due_on } : {}), ...(a.assignee_ids?.length ? { assignee_ids: a.assignee_ids } : {}) },
      hubId: a.hubId,
    }),
  );

// Corriger une étape en place : titre, échéance (vide = retirée) et assignés, par la porte des tâches.
export const useCorrectSubtask = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number; title: string; due_on: string; assignee_ids: number[] }) =>
    api(`/todos/${a.id}`, { method: "PATCH", body: { title: a.title, due_on: a.due_on, assignee_ids: a.assignee_ids }, hubId: a.hubId }),
  );

// L'ordre COMPLET des étapes d'une carte, écrit d'un coup.
export const useOrderSubtasks = (p: string) =>
  useCardAction(p, (a: { hubId: number; carteId: number; ids: number[] }) =>
    api(`/recordings/${a.carteId}/subtasks/reorder`, { method: "PATCH", body: { order: a.ids.map((id, position) => ({ id, position })) }, hubId: a.hubId }),
  );

export const useCheckSubtask = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number; completed: boolean }) =>
    api(`/todos/${a.id}`, { method: "PATCH", body: { completed: a.completed }, hubId: a.hubId }),
  );

export const useRemoveSubtask = (p: string) =>
  useCardAction(p, (a: { hubId: number; carteId: number; id: number }) =>
    api(`/recordings/${a.carteId}/subtasks/${a.id}`, { method: "DELETE", hubId: a.hubId }),
  );

export const useDiscardCard = (p: string) =>
  useCardAction(p, (a: { hubId: number; id: number }) => api(`/recordings/${a.id}`, { method: "DELETE", hubId: a.hubId }));
