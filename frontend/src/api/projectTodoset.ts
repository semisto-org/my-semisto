import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";

// L'onglet « Tâches » d'un projet : GET /api/v1/my/projects/:id/todoset
// (app/models/taches_du_projet.rb). Le projet est pris dans n'importe lequel de
// mes hubs ; les gestes passent par les portes existantes, avec le hub du
// projet en X-Hub-Id, comme « Mes tâches » (api/myTasks.ts).

export type TacheProjet = {
  id: number;
  title: string;
  completed: boolean;
  due_on: string | null;
  completable: boolean;
  // Une série porte ↻ à la place de la case ; une occurrence mène à sa série.
  recurrence: { role: "series" | "instance"; label: string | null; series_id: number | null } | null;
  assignees: { id: number; name: string }[];
  sous_taches: { total: number; done: number } | null;
  commentaires: number;
  notes: boolean;
};

export type GroupeTaches = { id: number; title: string; taches: TacheProjet[] };

export type ListeTaches = {
  id: number;
  title: string;
  description: string | null;
  terminee: boolean;
  taches: TacheProjet[];
  groupes: GroupeTaches[];
  terminees: TacheProjet[];
};

export type TodosetProjet = {
  id: number;
  title: string;
  // « Afficher les listes terminées », retenu par personne et par outil (v1 #792).
  listes_terminees_affichees: boolean;
  libres: { list_id: number | null; taches: TacheProjet[]; terminees: TacheProjet[] };
  listes: ListeTaches[];
};

export type EnTeteProjet = {
  id: number;
  name: string;
  hub_id: number;
  archived: boolean;
  read_only: boolean;
  outils: { messages?: number | null; documents?: number | null };
};

export type TachesDuProjet = { date: string; projet: EnTeteProjet; todoset: TodosetProjet | null };

export const projectTodosetKey = (id: string | number) => ["project-todoset", String(id)] as const;

export function useTachesDuProjet(id: string) {
  return useQuery({
    queryKey: projectTodosetKey(id),
    queryFn: ({ signal }) =>
      api<{ project_todoset: TachesDuProjet }>(`/my/projects/${encodeURIComponent(id)}/todoset`, { signal }).then((r) => r.project_todoset),
  });
}

// Rendre la promesse d'invalidation garde la mutation « en cours » jusqu'à ce
// que l'onglet soit rechargé : le focus se pose alors sur la liste à jour.
function useGeste<V>(id: string, appel: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["my-tasks"] });
      void client.invalidateQueries({ queryKey: homeQueryKey });
      // L'onglet Tâches de l'Academy montre les mêmes outils, projet par projet.
      return Promise.all([
        client.invalidateQueries({ queryKey: projectTodosetKey(id) }),
        client.invalidateQueries({ queryKey: ["academy", "taches"] }),
      ]);
    },
  });
}

export function useCocherTache(projetId: string) {
  return useGeste(projetId, (t: { id: number; hubId: number; fait: boolean }) =>
    api(`/recordings/${t.id}`, { method: "PATCH", body: { completed: t.fait }, hubId: t.hubId }),
  );
}

// Une liste ou un groupe : POST /todolists/:id/todos. Une tâche libre :
// POST /todosets/:id/todos (la liste système naît au premier jet).
export type Conteneur = { kind: "liste"; id: number } | { kind: "libre"; todosetId: number };

export function useAjouterTache(projetId: string) {
  return useGeste(projetId, (a: { conteneur: Conteneur; title: string; hubId: number }) =>
    api(a.conteneur.kind === "liste" ? `/todolists/${a.conteneur.id}/todos` : `/todosets/${a.conteneur.todosetId}/todos`, {
      method: "POST",
      body: { title: a.title },
      hubId: a.hubId,
    }),
  );
}
