import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { SessionTab, PageSession } from "./academySession";
import { api } from "./client";

// Les présences d'une session Academy : la matrice
// (GET /my/academy/sessions/:id/attendance, v1 `participant_lists/attendances#show`)
// et le Jour J (GET /my/academy/sessions/:id/day-of, v1 `participant_lists/day_of#show`).
// Garde de l'outil Formation : membre du projet, sans grant `academio`. Une case
// se bascule par le point existant POST /participant_lists/:id/attendance/toggle :
// nouvelle → présent·e, sinon présent·e ⇄ absent·e. La v1 n'a pas d'état
// « excusé·e » : il n'y en a pas ici non plus.

export type AttendanceSession = {
  id: number;
  nom: string;
  url: string;
  attendances_url: string;
  day_of_url: string;
  toggle_url: string;
  lecture: boolean;
};

// L'en-tête et les onglets de la session, comme sur la page Inscrit·es.
export type ApiSessionHeader = { session: PageSession["session"]; onglets: SessionTab[]; reglages: string | null };

export type PresenceClassSession = {
  id: number;
  debut: string;
  fin: string | null;
  jour: string;
  journee: boolean;
  heure: string | null;
  lieu: string | null;
};

export type PresenceState = "present" | "absent" | "unmarked";

export type AttendancePage = {
  session: AttendanceSession;
  entete: ApiSessionHeader;
  class_sessions: PresenceClassSession[];
  participants: { id: number; nom: string; checkboxes: PresenceState[] }[];
};

export type DayOfPerson = { id: number; nom: string; remarks: string | null; arrived: boolean };

export type DayOfPage = {
  session: AttendanceSession;
  entete: ApiSessionHeader;
  seance: PresenceClassSession | null;
  class_sessions: PresenceClassSession[];
  personnes: DayOfPerson[];
  arrived: number;
  write_to_group: string[];
  formateurs: { id: number; nom: string; telephone: string | null; email: string | null }[];
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function useAttendances(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "presences", id],
    queryFn: ({ signal }) =>
      api<{ academy_presences: AttendancePage }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/attendance`, { signal }).then((r) => r.academy_presences),
    enabled: valid(id),
    retry: false,
  });
}

export function useDayOf(id: string | undefined, classSession: string | null) {
  return useQuery({
    queryKey: ["academy", "jour-j", id, classSession ?? "auto"],
    queryFn: ({ signal }) =>
      api<{ academy_jour_j: DayOfPage }>(
        `/my/academy/sessions/${encodeURIComponent(id ?? "")}/day-of${classSession ? `?class=${encodeURIComponent(classSession)}` : ""}`,
        { signal },
      ).then((r) => r.academy_jour_j),
    enabled: valid(id),
    retry: false,
    // Changer de séance garde la liste affichée le temps de lire la suivante.
    placeholderData: (previous) => previous,
  });
}

// L'état qui suit une bascule, comme `Attendance.toggle!`.
export const afterToggle = (state: PresenceState): PresenceState => (state === "present" ? "absent" : "present");

export type Toggle = { seance: number; participant: number };

// La bascule, montrée tout de suite (on pointe d'un pouce, sur place) puis
// confirmée par la réponse ; un refus remet la case comme elle était.
export function useToggle(listId: number, id: string | undefined) {
  const client = useQueryClient();
  const reread = () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["academy", "presences", id] }),
      client.invalidateQueries({ queryKey: ["academy", "jour-j", id] }),
    ]);
  return useMutation({
    mutationFn: (b: Toggle) =>
      api<{ attendance: { present: boolean } }>(`/participant_lists/${listId}/attendance/toggle`, {
        method: "POST",
        body: { schedule_entry_recording_id: b.seance, participant_recording_id: b.participant },
      }),
    onMutate: async (b) => {
      await client.cancelQueries({ queryKey: ["academy", "presences", id] });
      await client.cancelQueries({ queryKey: ["academy", "jour-j", id] });
      const before = [
        ...client.getQueriesData<AttendancePage>({ queryKey: ["academy", "presences", id] }),
        ...client.getQueriesData<DayOfPage>({ queryKey: ["academy", "jour-j", id] }),
      ];
      client.setQueriesData<AttendancePage>({ queryKey: ["academy", "presences", id] }, (m) => {
        if (!m) return m;
        const col = m.class_sessions.findIndex((s) => s.id === b.seance);
        if (col < 0) return m;
        return {
          ...m,
          participants: m.participants.map((p) => (p.id === b.participant ? { ...p, checkboxes: p.checkboxes.map((c, i) => (i === col ? afterToggle(c) : c)) } : p)),
        };
      });
      client.setQueriesData<DayOfPage>({ queryKey: ["academy", "jour-j", id] }, (j) => {
        if (!j || j.seance?.id !== b.seance) return j;
        let arrived = j.arrived;
        const people = j.personnes.map((p) => {
          if (p.id !== b.participant) return p;
          arrived += p.arrived ? -1 : 1;
          return { ...p, arrived: !p.arrived };
        });
        return { ...j, personnes: people, arrived: arrived };
      });
      return { avant: before };
    },
    onError: (_e, _b, context) => {
      for (const [key, data] of context?.avant ?? []) client.setQueryData(key, data);
    },
    onSettled: reread,
  });
}
