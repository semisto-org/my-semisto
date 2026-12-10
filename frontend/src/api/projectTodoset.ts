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
  // « Déplacer… » de la page : les projets où j'écris (vide en lecture seule).
  destinations?: { id: number; name: string; hq: boolean }[];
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
function useGeste<V, R = unknown>(id: string, appel: (v: V) => Promise<R>) {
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

// Où naît la tâche dans son conteneur : en tête (v1 « Insérer une tâche » du menu de la liste, `en_tete`)
// ou sous une tâche (v1 `apres`) ; sans position, en fin de conteneur.
export type PositionAjout = { enTete: true } | { apres: number };

export function useAjouterTache(projetId: string) {
  return useGeste(projetId, (a: { conteneur: Conteneur; title: string; hubId: number; position?: PositionAjout }) =>
    api<{ recording?: { id: number } }>(a.conteneur.kind === "liste" ? `/todolists/${a.conteneur.id}/todos` : `/todosets/${a.conteneur.todosetId}/todos`, {
      method: "POST",
      body: { title: a.title, ...(a.position && "enTete" in a.position ? { en_tete: true } : {}), ...(a.position && "apres" in a.position ? { apres: a.position.apres } : {}) },
      hubId: a.hubId,
    }),
  );
}

// « Afficher les listes terminées » : le choix de la personne pour cet outil (v1 #792),
// retenu côté serveur (PATCH /my/projects/:id/todoset ; la clé est fixée par le serveur).
export function useRetenirListesTerminees(projetId: string) {
  return useGeste(projetId, (a: { affichees: boolean; hubId: number }) =>
    api(`/my/projects/${encodeURIComponent(projetId)}/todoset`, { method: "PATCH", body: { listes_terminees_affichees: a.affichees }, hubId: a.hubId }),
  );
}

// Archiver un groupe (v1 « Archiver » du menu du groupe) : POST /recordings/:id/archive.
export function useArchiverGroupe(projetId: string) {
  return useGeste(projetId, (a: { groupeId: number; hubId: number }) => api(`/recordings/${a.groupeId}/archive`, { method: "POST", hubId: a.hubId }));
}

// ── Organiser l'outil : groupes, ordre, déplacement (v1 `todo_groups`,
// `todolists#reorder`, `todosets#move`) ──────────────────────────────────────
//   · POST  /todolists/:id/todo_groups { title } : un groupe naît dans sa liste ;
//   · PATCH /todo_groups/:id { title } : le renommer ;
//   · PATCH /todolists/:id/todo_groups/reorder { order: [{ id, position }] } ;
//   · PATCH /todosets/:id/todolists/reorder { order: [{ id, position }] } : l'ordre
//     COMPLET des listes de l'outil ;
//   · POST  /todosets/:id/move { target_project_id } : toutes les listes (et les
//     tâches libres) vers un autre projet.

export function useAjouterGroupe(projetId: string) {
  return useGeste(projetId, (a: { listeId: number; title: string; hubId: number }) =>
    api<{ recording: { id: number } }>(`/todolists/${a.listeId}/todo_groups`, { method: "POST", body: { title: a.title }, hubId: a.hubId }),
  );
}

export function useRenommerGroupe(projetId: string) {
  return useGeste(projetId, (a: { groupeId: number; title: string; hubId: number }) =>
    api(`/todo_groups/${a.groupeId}`, { method: "PATCH", body: { title: a.title }, hubId: a.hubId }),
  );
}

const ordre = (ids: number[]) => ids.map((id, position) => ({ id, position }));

export function useOrdonnerListes(projetId: string) {
  return useGeste(projetId, (a: { todosetId: number; ids: number[]; hubId: number }) =>
    api(`/todosets/${a.todosetId}/todolists/reorder`, { method: "PATCH", body: { order: ordre(a.ids) }, hubId: a.hubId }),
  );
}

export function useOrdonnerGroupes(projetId: string) {
  return useGeste(projetId, (a: { listeId: number; ids: number[]; hubId: number }) =>
    api(`/todolists/${a.listeId}/todo_groups/reorder`, { method: "PATCH", body: { order: ordre(a.ids) }, hubId: a.hubId }),
  );
}

export function useDeplacerOutil(projetId: string) {
  return useGeste(projetId, (a: { todosetId: number; cible: number; hubId: number }) =>
    api<{ moved: boolean; target_project_id: number; todoset_id: number | null }>(`/todosets/${a.todosetId}/move`, {
      method: "POST",
      body: { target_project_id: a.cible },
      hubId: a.hubId,
    }),
  );
}

// Le nouvel ordre quand `id` monte ou descend d'un cran parmi les éléments
// VISIBLES (une liste terminée repliée n'est pas un cran). Les autres gardent leur
// place relative : `null` si `id` est déjà au bout.
export function deplacerDansLOrdre(tous: number[], visibles: number[], id: number, vers: "haut" | "bas"): number[] | null {
  const i = visibles.indexOf(id);
  const voisin = visibles[vers === "haut" ? i - 1 : i + 1];
  if (i < 0 || voisin === undefined) return null;
  const sans = tous.filter((x) => x !== id);
  const j = sans.indexOf(voisin);
  sans.splice(vers === "haut" ? j : j + 1, 0, id);
  return sans;
}
