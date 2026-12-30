import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { OngletSession, PageSession } from "./academySession";
import { api } from "./client";

// Les présences d'une session Academy : la matrice
// (GET /my/academy/sessions/:id/attendance, v1 `participant_lists/attendances#show`)
// et le Jour J (GET /my/academy/sessions/:id/day-of, v1 `participant_lists/day_of#show`).
// Garde de l'outil Formation : membre du projet, sans grant `academio`. Une case
// se bascule par le point existant POST /participant_lists/:id/attendance/toggle :
// nouvelle → présent·e, sinon présent·e ⇄ absent·e. La v1 n'a pas d'état
// « excusé·e » : il n'y en a pas ici non plus.

export type SessionPresences = {
  id: number;
  nom: string;
  url: string;
  presences_url: string;
  jour_j_url: string;
  bascule_url: string;
  lecture: boolean;
};

// L'en-tête et les onglets de la session, comme sur la page Inscrit·es.
export type EnteteSessionApi = { session: PageSession["session"]; onglets: OngletSession[]; reglages: string | null };

export type SeancePresence = {
  id: number;
  debut: string;
  fin: string | null;
  jour: string;
  journee: boolean;
  heure: string | null;
  lieu: string | null;
};

export type EtatPresence = "present" | "absent" | "unmarked";

export type PagePresences = {
  session: SessionPresences;
  entete: EnteteSessionApi;
  seances: SeancePresence[];
  participants: { id: number; nom: string; cases: EtatPresence[] }[];
};

export type PersonneJourJ = { id: number; nom: string; remarques: string | null; arrive: boolean };

export type PageJourJ = {
  session: SessionPresences;
  entete: EnteteSessionApi;
  seance: SeancePresence | null;
  seances: SeancePresence[];
  personnes: PersonneJourJ[];
  arrives: number;
  ecrire_au_groupe: string[];
  formateurs: { id: number; nom: string; telephone: string | null; email: string | null }[];
};

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function usePresences(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "presences", id],
    queryFn: ({ signal }) =>
      api<{ academy_presences: PagePresences }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/attendance`, { signal }).then((r) => r.academy_presences),
    enabled: valide(id),
    retry: false,
  });
}

export function useJourJ(id: string | undefined, seance: string | null) {
  return useQuery({
    queryKey: ["academy", "jour-j", id, seance ?? "auto"],
    queryFn: ({ signal }) =>
      api<{ academy_jour_j: PageJourJ }>(
        `/my/academy/sessions/${encodeURIComponent(id ?? "")}/day-of${seance ? `?seance=${encodeURIComponent(seance)}` : ""}`,
        { signal },
      ).then((r) => r.academy_jour_j),
    enabled: valide(id),
    retry: false,
    // Changer de séance garde la liste affichée le temps de lire la suivante.
    placeholderData: (precedent) => precedent,
  });
}

// L'état qui suit une bascule, comme `Attendance.toggle!`.
export const apresBascule = (etat: EtatPresence): EtatPresence => (etat === "present" ? "absent" : "present");

export type Bascule = { seance: number; participant: number };

// La bascule, montrée tout de suite (on pointe d'un pouce, sur place) puis
// confirmée par la réponse ; un refus remet la case comme elle était.
export function useBasculer(listeId: number, id: string | undefined) {
  const client = useQueryClient();
  const relire = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["academy", "presences", id] }),
      client.invalidateQueries({ queryKey: ["academy", "jour-j", id] }),
    ]);
  return useMutation({
    mutationFn: (b: Bascule) =>
      api<{ attendance: { present: boolean } }>(`/participant_lists/${listeId}/attendance/toggle`, {
        method: "POST",
        body: { schedule_entry_recording_id: b.seance, participant_recording_id: b.participant },
      }),
    onMutate: async (b) => {
      await client.cancelQueries({ queryKey: ["academy", "presences", id] });
      await client.cancelQueries({ queryKey: ["academy", "jour-j", id] });
      const avant = [
        ...client.getQueriesData<PagePresences>({ queryKey: ["academy", "presences", id] }),
        ...client.getQueriesData<PageJourJ>({ queryKey: ["academy", "jour-j", id] }),
      ];
      client.setQueriesData<PagePresences>({ queryKey: ["academy", "presences", id] }, (m) => {
        if (!m) return m;
        const col = m.seances.findIndex((s) => s.id === b.seance);
        if (col < 0) return m;
        return {
          ...m,
          participants: m.participants.map((p) => (p.id === b.participant ? { ...p, cases: p.cases.map((c, i) => (i === col ? apresBascule(c) : c)) } : p)),
        };
      });
      client.setQueriesData<PageJourJ>({ queryKey: ["academy", "jour-j", id] }, (j) => {
        if (!j || j.seance?.id !== b.seance) return j;
        let arrives = j.arrives;
        const personnes = j.personnes.map((p) => {
          if (p.id !== b.participant) return p;
          arrives += p.arrive ? -1 : 1;
          return { ...p, arrive: !p.arrive };
        });
        return { ...j, personnes, arrives };
      });
      return { avant };
    },
    onError: (_e, _b, contexte) => {
      for (const [cle, donnees] of contexte?.avant ?? []) client.setQueryData(cle, donnees);
    },
    onSettled: relire,
  });
}
