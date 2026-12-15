import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { apiDuSeau } from "../pages/projet/seauDesTaches";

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
  // Le « Filtrer… » en vigueur (v1 : sous un filtre, les listes terminées ne se replient plus).
  filtre?: string | null;
  // « Me notifier quand des tâches sont ajoutées » : mon abonnement à l'outil (v1 ISC-890).
  abonne?: boolean;
  // Les gestes groupés (v1 #791), vides en lecture seule : les personnes à assigner, les listes et groupes où ranger un lot.
  personnes?: { id: number; name: string }[];
  cibles?: { id: number; title: string; liste: string | null }[];
  // La page d'une liste : les autres listes de l'outil dont elle peut devenir un groupe.
  autres_listes?: { id: number; title: string }[];
};

export type EnTeteProjet = {
  id: number;
  name: string;
  hub_id: number;
  archived: boolean;
  read_only: boolean;
  // La section « Tâches » du collectif (hors projet) plutôt que l'onglet d'un projet.
  collectif?: boolean;
  outils: { messages?: number | null; documents?: number | null };
};

export type TachesDuProjet = { date: string; projet: EnTeteProjet; todoset: TodosetProjet | null };

export const projectTodosetKey = (id: string | number) => ["project-todoset", String(id)] as const;

// `q` : le « Filtrer… » de la v1 (titre et corps des tâches, accents ignorés), fait au serveur ; changer de filtre garde l'écran monté.
export function useTachesDuProjet(id: string, q = "") {
  const filtre = q.trim();
  return useQuery<TachesDuProjet>({
    queryKey: [...projectTodosetKey(id), "filtre", filtre],
    queryFn: ({ signal }) =>
      api<{ project_todoset: TachesDuProjet }>(`${apiDuSeau(id)}/todoset${filtre ? `?q=${encodeURIComponent(filtre)}` : ""}`, { signal }).then((r) => r.project_todoset),
    placeholderData: keepPreviousData,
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
    api(`${apiDuSeau(projetId)}/todoset`, { method: "PATCH", body: { listes_terminees_affichees: a.affichees }, hubId: a.hubId }),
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

// Une liste devient un groupe d'une autre liste de l'outil (POST /todolists/:id/demote),
// un groupe devient une liste (POST /todo_groups/:id/promote). Même recording : tâches,
// commentaires et historique suivent.
export function useTransformerEnGroupe(projetId: string) {
  return useGeste(projetId, (a: { listeId: number; cibleId: number; hubId: number }) =>
    api(`/todolists/${a.listeId}/demote`, { method: "POST", body: { target_todolist_id: a.cibleId }, hubId: a.hubId }),
  );
}

export function usePromouvoirGroupe(projetId: string) {
  return useGeste(projetId, (a: { groupeId: number; hubId: number }) => api(`/todo_groups/${a.groupeId}/promote`, { method: "POST", hubId: a.hubId }));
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

// Le glisser-déposer des tâches (ISC-613) : l'ordre COMPLET des tâches à faire du
// conteneur d'arrivée (liste ou groupe) ; une tâche venue d'ailleurs y est d'abord déménagée.
export function useOrdonnerTaches(projetId: string) {
  return useGeste(projetId, (a: { conteneurId: number; ids: number[]; hubId: number }) =>
    api(`/todolists/${a.conteneurId}/todos/reorder`, { method: "PATCH", body: { order: ordre(a.ids) }, hubId: a.hubId }),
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

// ── Les gestes de l'outil : « Me notifier… » (v1 ISC-890) et les gestes groupés (v1 #791) ──────────────────────────
//   · POST/DELETE /recordings/:todosetId/subscription : mon abonnement aux ajouts de l'outil ;
//   · POST /todosets/:id/todos/bulk { bulk_action, ids, assignee_ids, due_on, days, target_id, confirmed }.

export function useAbonnementOutil(projetId: string) {
  return useGeste(projetId, (a: { todosetId: number; suivre: boolean; hubId: number }) =>
    api(`/recordings/${a.todosetId}/subscription`, { method: a.suivre ? "POST" : "DELETE", hubId: a.hubId }),
  );
}

export type GesteGroupe = "assign" | "due" | "shift" | "move" | "archive" | "trash";
export type ResultatGroupe = { bulk_action: GesteGroupe; count: number; absent_assignees: { id: number; name: string; back_on: string | null }[] };

export function useGesteGroupe(projetId: string) {
  return useGeste(projetId, (a: { todosetId: number; hubId: number; action: GesteGroupe; ids: number[]; personne?: number; echeance?: string; jours?: number; cible?: number }) =>
    api<ResultatGroupe>(`/todosets/${a.todosetId}/todos/bulk`, {
      method: "POST",
      hubId: a.hubId,
      body: {
        bulk_action: a.action,
        ids: a.ids,
        ...(a.personne ? { assignee_ids: [a.personne] } : {}),
        ...(a.echeance ? { due_on: a.echeance } : {}),
        ...(a.jours !== undefined ? { days: a.jours } : {}),
        ...(a.cible ? { target_id: a.cible } : {}),
        ...(a.action === "trash" ? { confirmed: true } : {}),
      },
    }),
  );
}

// Le compte rendu de la v1 (`flash.todos.bulk_*`) : il dit COMBIEN de tâches ont bougé, un lot où certaines n'avaient pas
// d'échéance en décale moins qu'on n'en avait cochées, et il faut le voir.
export function compteRendu(action: GesteGroupe, n: number): string {
  const s = n > 1 ? "s" : "";
  switch (action) {
    case "assign":
      return n === 0 ? "Aucune tâche réassignée." : `${n} tâche${s} réassignée${s}.`;
    case "due":
      return n === 0 ? "Aucune échéance posée." : `Échéance posée sur ${n} tâche${s}.`;
    case "shift":
      return n === 0 ? "Aucune tâche décalée : les tâches sans échéance ne bougent pas." : `${n} tâche${s} décalée${s}.`;
    case "move":
      return n === 0 ? "Aucune tâche déplacée." : `${n} tâche${s} déplacée${s}.`;
    case "archive":
      return n === 0 ? "Aucune tâche archivée." : `${n} tâche${s} archivée${s}.`;
    case "trash":
      return n === 0 ? "Aucune tâche mise à la corbeille." : `${n} tâche${s} mise${s} à la corbeille.`;
  }
}
