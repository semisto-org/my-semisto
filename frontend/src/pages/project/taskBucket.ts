// Où vivent des tâches : l'onglet Tâches d'un projet (son id), ou la section
// « Tâches » du collectif, hors projet (`COLLECTIVE`). Les écrans sont les mêmes ;
// seules leurs adresses changent, écrites une fois ici.
//   · API : /my/projects/:id/… ou /my/hub_tasks/… (todoset, todolists/:id, todos/:id) ;
//   · pages : /projects/:id/… ou /tasks/… (todolists/:id, todos/:id).

export const COLLECTIVE = "collectif";

export type Bucket = string | number;

export const isCollective = (bucket: Bucket | undefined) => bucket === COLLECTIVE;

// Le seau d'une route : l'`id` du projet, ou la section quand la route n'en a pas (/tasks/…).
export const routeBucket = (id: string | undefined): string => id || COLLECTIVE;

export const bucketApi = (bucket: Bucket) => (isCollective(bucket) ? "/my/hub_tasks" : `/my/projects/${encodeURIComponent(String(bucket))}`);

export const bucketPages = (bucket: Bucket) => (isCollective(bucket) ? "/tasks" : `/projects/${bucket}`);

// L'écran des listes : l'onglet Tâches du projet, ou la section elle-même.
export const taskScreen = (bucket: Bucket) => (isCollective(bucket) ? "/tasks" : `/projects/${bucket}/tasks`);
