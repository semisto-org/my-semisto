import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { projectTodosetKey } from "./projectTodoset";

// Le Hill Chart d'un projet : GET /api/v1/my/projects/:id/hill_chart
// (app/models/colline_du_projet.rb). Les écritures passent par les portes du
// même contrôleur, avec le hub du projet en X-Hub-Id.

export type ListeColline = { id: number; title: string; suivie: boolean; position: number; couleur: string };
export type PointColline = { liste_id: number; title: string; couleur: string; position: number };
export type Personne = { id: number; name: string };

export type Instantane = {
  id: number;
  created_at: string;
  auteur: Personne | null;
  note_html: string | null;
  commentaires: number;
  points: PointColline[];
};

export type CollineDuProjet = {
  date: string;
  projet: { id: number; name: string; hub_id: number; archived: boolean; read_only: boolean };
  todoset: { id: number; title: string };
  listes: ListeColline[];
  instantanes: Instantane[];
  abonnes: Personne[];
  personnes: Personne[];
};

export const collineKey = (id: string | number) => ["project-hill-chart", String(id)] as const;

export function useCollineDuProjet(id: string) {
  return useQuery({
    queryKey: collineKey(id),
    queryFn: ({ signal }) =>
      api<{ hill_chart: CollineDuProjet }>(`/my/projects/${encodeURIComponent(id)}/hill_chart`, { signal }).then((r) => r.hill_chart),
    enabled: id !== "",
  });
}

// Chaque écriture répond avec la colline relue : elle remplace le cache.
function useGesteColline<V>(id: string, appel: (v: V) => Promise<{ hill_chart: CollineDuProjet }>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSuccess: (r) => {
      client.setQueryData(collineKey(id), r.hill_chart);
      void client.invalidateQueries({ queryKey: projectTodosetKey(id) });
    },
  });
}

export type Notification = "subscribers" | "selected" | "none";

export function useEnregistrerMiseAJour(id: string) {
  return useGesteColline(
    id,
    (m: { hubId: number; positions: Record<string, number>; note: string; notify: Notification; notifyUserIds: number[] }) =>
      api(`/my/projects/${encodeURIComponent(id)}/hill_chart/updates`, {
        method: "POST",
        hubId: m.hubId,
        body: { positions: m.positions, note: m.note, notify: m.notify, notify_user_ids: m.notifyUserIds },
      }),
  );
}

export function useSuivreListe(id: string) {
  return useGesteColline(id, (m: { hubId: number; listeId: number; suivre: boolean }) =>
    api(`/my/projects/${encodeURIComponent(id)}/hill_chart/lists/${m.listeId}/tracking`, {
      method: m.suivre ? "POST" : "DELETE",
      hubId: m.hubId,
    }),
  );
}

// ── Modèles de liste ─────────────────────────────────────────────────────────

export type ModeleDeListe = { id: number; name: string; tasks: number; items: { title: string; offset: string | null }[] };
export type ModelesDeListe = {
  projet: { id: number; name: string; hub_id: number };
  todoset: { id: number; title: string };
  todolist_templates: ModeleDeListe[]; can_manage: boolean; read_only: boolean };

export const modelesKey = (id: string | number) => ["project-todolist-templates", String(id)] as const;

export function useModelesDeListe(id: string) {
  return useQuery({
    queryKey: modelesKey(id),
    queryFn: ({ signal }) => api<ModelesDeListe>(`/my/projects/${encodeURIComponent(id)}/todolist_templates`, { signal }),
    enabled: id !== "",
  });
}

export function useUtiliserModele(id: string) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (m: { hubId: number; templateId: number; anchor: string }) =>
      api<{ liste: { id: number; title: string; tasks: number } }>(`/my/projects/${encodeURIComponent(id)}/template_copies`, {
        method: "POST",
        hubId: m.hubId,
        body: { template_id: m.templateId, anchor: m.anchor },
      }),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: projectTodosetKey(id) });
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
    },
  });
}
