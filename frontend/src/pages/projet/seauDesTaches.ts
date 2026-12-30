// Où vivent des tâches : l'onglet Tâches d'un projet (son id), ou la section
// « Tâches » du collectif, hors projet (`COLLECTIF`). Les écrans sont les mêmes ;
// seules leurs adresses changent, écrites une fois ici.
//   · API : /my/projects/:id/… ou /my/hub_tasks/… (todoset, todolists/:id, todos/:id) ;
//   · pages : /projects/:id/… ou /tasks/… (todolists/:id, todos/:id).

export const COLLECTIF = "collectif";

export type Seau = string | number;

export const estCollectif = (seau: Seau | undefined) => seau === COLLECTIF;

// Le seau d'une route : l'`id` du projet, ou la section quand la route n'en a pas (/tasks/…).
export const seauDeLaRoute = (id: string | undefined): string => id || COLLECTIF;

export const apiDuSeau = (seau: Seau) => (estCollectif(seau) ? "/my/hub_tasks" : `/my/projects/${encodeURIComponent(String(seau))}`);

export const pagesDuSeau = (seau: Seau) => (estCollectif(seau) ? "/tasks" : `/projects/${seau}`);

// L'écran des listes : l'onglet Tâches du projet, ou la section elle-même.
export const ecranDesTaches = (seau: Seau) => (estCollectif(seau) ? "/tasks" : `/projects/${seau}/tasks`);
