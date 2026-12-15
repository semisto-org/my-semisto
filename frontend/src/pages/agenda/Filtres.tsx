import type { FiltresChoix } from "../../api/agenda";

// Les projets d'un filtre qu'on connaît : un identifiant inconnu (la sentinelle `projets=0` d'un filtre qui ne
// retient rien) ne compte pas.
export function projetsConnus(ids: number[], choix: FiltresChoix | undefined): number {
  if (!choix) return ids.length;
  const connus = new Set(choix.projets.map((p) => p.id));
  return ids.filter((i) => connus.has(i)).length;
}

