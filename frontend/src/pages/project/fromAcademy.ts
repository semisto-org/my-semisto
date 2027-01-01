import { useSearchParams } from "react-router";

// Les pages d'une liste et d'une tâche s'ouvrent depuis l'onglet Tâches d'un projet, depuis Academy › Tâches
// (`?from=academy`) ou depuis la liste d'une activité Academy (`?from=activity-12`, le numéro de son
// adresse) : le fil d'Ariane et les retours reviennent alors là d'où l'on vient.
// Borné : seules ces deux formes sont reconnues, toute autre est ignorée (jamais une adresse libre).
export type Origin = {
  query: string;
  back: string;
  // Le retour dans le fil d'Ariane, et sur une page introuvable.
  label: string;
  see: string;
  activity: boolean;
};

export const FROM_ACADEMY: Origin = { query: "?from=academy", back: "/academy/tasks", label: "Academy › Tâches", see: "Voir les tâches d'Academy", activity: false };

export const fromActivity = (sessionId: number | string): Origin => ({
  query: `?from=activity-${sessionId}`,
  back: `/academy/sessions/${sessionId}/tasks`,
  label: "Tâches de l'activité",
  see: "Voir les tâches de l'activité",
  activity: true,
});

export function useOrigin(): Origin | null {
  const [params] = useSearchParams();
  const from = params.get("from");
  if (from === "academy") return FROM_ACADEMY;
  const activity = from?.match(/^activity-([1-9]\d*)$/)?.[1];
  return activity ? fromActivity(activity) : null;
}
