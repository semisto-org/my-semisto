import { useSearchParams } from "react-router";

// Les pages d'une liste et d'une tâche s'ouvrent depuis l'onglet Tâches d'un projet ou depuis Academy › Tâches.
// Depuis Academy, le lien porte `?from=academy` : le fil d'Ariane et les retours reviennent alors à Academy › Tâches.
// Borné : seule cette valeur exacte est reconnue, toute autre est ignorée (jamais une adresse libre).
export const DEPUIS_ACADEMY = "?from=academy";
export const TACHES_ACADEMY = "/academy/tasks";

export function useDepuisAcademy(): boolean {
  const [params] = useSearchParams();
  return params.get("from") === "academy";
}
