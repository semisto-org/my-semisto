import { keepPreviousData, useInfiniteQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Cursor, ActivityLink } from "./projectActivity";

// GET /api/v1/my/activity : « Mon activité », mes événements du hub courant,
// par tranches (app/models/my_activity.rb, moteur v1 `ActivityDays`).

export type BatchItem = { id: string; title: string; checkmark: boolean; link: ActivityLink | null };

export type ActivityEntry = {
  id: string;
  at: string;
  hour: string; // « il y a 5 minutes », ou « 14:02 » au-delà
  sentence: string;
  context: string | null; // le projet
  excerpt: string | null;
  link: ActivityLink | null; // null pour une fournée : chacun de ses éléments porte le sien
  elements: BatchItem[];
};

export type MyActivityDay = {
  date: string; // AAAA-MM-JJ
  today: boolean;
  more_available: boolean; // la suite d'une journée commencée dans la tranche précédente
  silence: number; // jours pleins sans activité au-dessus de cette journée
  entries: ActivityEntry[];
};

export type ThreadPerson = { id: number; name: string; display_name: string; me: boolean };

export type MyActivity = { days: MyActivityDay[]; more_available: Cursor | null; person?: ThreadPerson; period_days?: number };

// Sans `personne` : mon activité (GET /my/activity). Avec : « Ce que X a fait
// récemment » (GET /people/:id/activity), lu dans le hub où on l'a rencontrée,
// sur les `days` derniers jours (7, 30 ou 90 comme la v1 ; 30 par défaut).
// `enRapport` : le fil est le corps d'un rapport qui porte déjà son titre (h1) et
// son sélecteur de personne : le fil n'en pose ni h1 ni focus d'arrivée.
export type AimedPerson = { id: number; hubId: number | null; days?: number; enRapport?: boolean };

export function useMyActivity(q: string, person?: AimedPerson) {
  return useInfiniteQuery<MyActivity>({
    queryKey: person ? ["person-activity", person.id, person.hubId, person.days ?? 30, q] : ["my-activity", q],
    initialPageParam: null,
    // Pendant qu'un nouveau filtre se charge, le fil précédent reste affiché.
    placeholderData: keepPreviousData,
    queryFn: ({ signal, pageParam }) => {
      const cursor = pageParam as Cursor | null;
      const params = new URLSearchParams(q ? { q } : {});
      if (person?.days) params.set("days", String(person.days));
      if (cursor) {
        params.set("cursor_at", cursor.cursor_at);
        params.set("cursor_id", String(cursor.cursor_id));
        params.set("after_day", cursor.after_day);
      }
      const query = params.toString();
      if (person) {
        return api<{ person_activity: MyActivity }>(`/people/${person.id}/activity${query ? `?${query}` : ""}`, { signal, hubId: person.hubId }).then(
          (r) => r.person_activity,
        );
      }
      return api<{ my_activity: MyActivity }>(`/my/activity${query ? `?${query}` : ""}`, { signal }).then((r) => r.my_activity);
    },
    getNextPageParam: (last) => last.more_available ?? undefined,
  });
}
