import { keepPreviousData, useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Curseur, LienActivite } from "./projectActivity";

// GET /api/v1/my/activity : « Mon activité », mes événements du hub courant,
// par tranches (app/models/mon_activite.rb, moteur v1 `ActivityDays`).

export type ElementFournee = { id: string; titre: string; coche: boolean; lien: LienActivite | null };

export type EntreeActivite = {
  id: string;
  at: string;
  heure: string; // « il y a 5 minutes », ou « 14:02 » au-delà
  phrase: string;
  contexte: string | null; // le projet
  extrait: string | null;
  lien: LienActivite | null; // null pour une fournée : chacun de ses éléments porte le sien
  elements: ElementFournee[];
};

export type JourMonActivite = {
  date: string; // AAAA-MM-JJ
  aujourdhui: boolean;
  suite: boolean; // la suite d'une journée commencée dans la tranche précédente
  silence: number; // jours pleins sans activité au-dessus de cette journée
  entrees: EntreeActivite[];
};

export type MonActivite = { jours: JourMonActivite[]; suite: Curseur | null };

export function useMonActivite(q: string) {
  return useInfiniteQuery<MonActivite>({
    queryKey: ["my-activity", q],
    initialPageParam: null,
    // Pendant qu'un nouveau filtre se charge, le fil précédent reste affiché.
    placeholderData: keepPreviousData,
    queryFn: ({ signal, pageParam }) => {
      const curseur = pageParam as Curseur | null;
      const params = new URLSearchParams(q ? { q } : {});
      if (curseur) {
        params.set("cursor_at", curseur.cursor_at);
        params.set("cursor_id", String(curseur.cursor_id));
        params.set("after_day", curseur.after_day);
      }
      const query = params.toString();
      return api<{ my_activity: MonActivite }>(`/my/activity${query ? `?${query}` : ""}`, { signal }).then((r) => r.my_activity);
    },
    getNextPageParam: (derniere) => derniere.suite ?? undefined,
  });
}
