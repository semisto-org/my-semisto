import type { ChoiceFilters } from "../../api/agenda";

// Les projets d'un filtre qu'on connaît : un identifiant inconnu (la sentinelle `projets=0` d'un filtre qui ne
// retient rien) ne compte pas.
export function knownProjects(ids: number[], choice: ChoiceFilters | undefined): number {
  if (!choice) return ids.length;
  const known = new Set(choice.projects.map((p) => p.id));
  return ids.filter((i) => known.has(i)).length;
}

