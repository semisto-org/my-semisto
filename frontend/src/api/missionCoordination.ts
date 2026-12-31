import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Mission } from "./memberMissions";

// La coordination d'une mission des Food Forest Heroes (v2), côté admin du hub,
// référent et Hero : créer et corriger (app/controllers/api/v1/my_mission_admin_controller.rb),
// trancher une idée, l'équipe, les heures et l'enveloppe, l'engagement
// (my_mission_team_controller.rb). Les phrases arrivent écrites, dans les clés
// i18n de la v1. Chaque geste rend la mission relue : l'écran de la mission
// n'a rien à recharger.

const key = ["member-missions"] as const;

type Label = { key: string; label: string };
export type MissionPerson = { id: number; name: string };

export type ResultRow = { id?: number; title: string; achieved: boolean };
export type IndicatorRow = { id?: number; name: string; unit: string; target: number | null; value: number };
export type PhotoRow = { id: number; caption: string; url: string };

export type MissionValues = {
  id: number | null;
  hub_id: number;
  title: string;
  description_html: string;
  status: string;
  category: string | null;
  duration_kind: string;
  starts_on: string | null;
  ends_on: string | null;
  places: number;
  hours_envelope: number | null;
  location_kind: string;
  location: string;
  first_step: boolean;
  referent_id: number | null;
  outcomes: Required<ResultRow>[];
  indicators: Required<IndicatorRow>[];
  photos: PhotoRow[];
};

export type MissionForm = {
  mission: MissionValues;
  hubs: { id: number; name: string }[];
  candidates: (MissionPerson & { hub_id: number })[];
  default_referents: Record<string, MissionPerson | null>;
  statuses: Label[];
  categories: Label[];
  duration_kinds: Label[];
  location_kinds: Label[];
  limits: { max_photos: number; places: number };
};

// Ce que l'écran envoie : les listes remplacent les listes ; une photo nouvelle
// porte `image`, le `signed_id` de son envoi direct.
export type MissionBody = {
  mission: {
    hub_id?: number;
    title: string;
    description_html: string;
    status: string;
    category: string | null;
    duration_kind: string;
    starts_on: string | null;
    ends_on: string | null;
    places: number | string;
    hours_envelope: string | null;
    location_kind: string;
    location: string;
    first_step: boolean;
    referent_id: number | null;
    outcomes: ResultRow[];
    indicators: { id?: number; name: string; unit: string; target: string | null; value: string }[];
    photos: { id?: number; caption: string; image?: string }[];
  };
  default_referent: boolean;
};

export type Answer = { mission: Mission; notice: string };

export function useMissionForm(id: string | null) {
  return useQuery<MissionForm>({
    queryKey: [...key, "form", id ?? "new"],
    queryFn: ({ signal }) =>
      api<{ mission_form: MissionForm }>(id ? `/my/missions/${id}/form` : "/my/missions/new/form", { signal }).then((r) => r.mission_form),
    // Un formulaire ouvert est relu à chaque visite : on ne ressert pas un état périmé.
    gcTime: 0,
  });
}

function fileMission(client: ReturnType<typeof useQueryClient>, r: { member_mission: Mission; notice: string }): Answer {
  client.setQueryData([...key, "one", String(r.member_mission.id)], r.member_mission);
  void client.invalidateQueries({ queryKey: [...key, "list"] });
  return { mission: r.member_mission, notice: r.notice };
}

export function useSaveMission(id: string | null) {
  const client = useQueryClient();
  return useMutation<Answer, Error, MissionBody>({
    mutationFn: (body) =>
      api<{ member_mission: Mission; notice: string }>(id ? `/my/missions/${id}` : "/my/missions", { method: id ? "PATCH" : "POST", body: body }).then((r) => {
        void client.invalidateQueries({ queryKey: [...key, "team", String(r.member_mission.id)] });
        return fileMission(client, r);
      }),
  });
}

export function useDecisionIdea(id: number) {
  const client = useQueryClient();
  return useMutation<Answer, Error, { decision: "accept" | "decline"; note: string }>({
    mutationFn: ({ decision, note }) =>
      api<{ member_mission: Mission; notice: string }>(`/my/missions/${id}/${decision}`, { method: "POST", body: { note } }).then((r) => {
        void client.invalidateQueries({ queryKey: [...key, "team", String(id)] });
        return fileMission(client, r);
      }),
  });
}

// ── L'équipe, les heures, l'enveloppe ───────────────────────────────────────

export type MissionTeam = {
  mission: { id: number; title: string; role: boolean; project: { id: number; name: string } | null };
  admin: boolean;
  can_review: boolean;
  places: number;
  free_places: number;
  team: { id: number; status: "pending" | "active"; member: MissionPerson }[];
  candidates?: MissionPerson[];
  projects?: { id: number; name: string }[];
  hours?: {
    envelope: number | null;
    envelope_label: string;
    only_enlarge: boolean;
    flags: { id: number; who: string | null; line: string | null; own: boolean; own_text: string }[];
  };
};

export function useMissionTeam(id: string) {
  return useQuery<MissionTeam>({
    queryKey: [...key, "team", id],
    queryFn: ({ signal }) => api<{ mission_team: MissionTeam }>(`/my/missions/${id}/team`, { signal }).then((r) => r.mission_team),
  });
}

export type TeamAction =
  | { gesture: "assign"; member_id: number }
  | { gesture: "unassign"; assignment_id: number }
  | { gesture: "project"; project_id: number }
  | { gesture: "create_project" }
  | { gesture: "clear_flag"; flag_id: number }
  | { gesture: "envelope"; hours_envelope: string };

export function useTeamAction(id: string) {
  const client = useQueryClient();
  return useMutation<Answer, Error, TeamAction>({
    mutationFn: async (g) => {
      const base = `/my/missions/${id}`;
      const [path, method, body] = ((): [string, "POST" | "DELETE" | "PATCH", unknown] => {
        switch (g.gesture) {
          case "assign":
            return [`${base}/assignments`, "POST", { member_id: g.member_id }];
          case "unassign":
            return [`${base}/assignments/${g.assignment_id}`, "DELETE", undefined];
          case "project":
            return [`${base}/project`, "POST", { project_id: g.project_id }];
          case "create_project":
            return [`${base}/project`, "POST", { create: true }];
          case "clear_flag":
            return [`${base}/flags/${g.flag_id}/clear`, "POST", {}];
          case "envelope":
            return [`${base}/envelope`, "PATCH", { hours_envelope: g.hours_envelope }];
        }
      })();
      const r = await api<{ member_mission: Mission; mission_team: MissionTeam; notice: string }>(path, { method, body });
      client.setQueryData([...key, "team", id], r.mission_team);
      return fileMission(client, r);
    },
  });
}

// ── L'engagement ────────────────────────────────────────────────────────────

export type Commitment = {
  mission: { id: number; title: string };
  title: string;
  intro: string;
  note_title: string;
  note: { title: string; text: string }[];
  tick: string;
  state: "pending" | "active";
  accepted: string | null;
};

export function useCommitment(id: string) {
  return useQuery<Commitment>({
    queryKey: [...key, "engagement", id],
    queryFn: ({ signal }) => api<{ commitment: Commitment }>(`/my/missions/${id}/engagement`, { signal }).then((r) => r.commitment),
  });
}

export function useAcceptCommitment(id: string) {
  const client = useQueryClient();
  return useMutation<Answer, Error, void>({
    mutationFn: () =>
      api<{ member_mission: Mission; notice: string }>(`/my/missions/${id}/engagement`, { method: "POST", body: { commitment: true } }).then((r) => {
        void client.invalidateQueries({ queryKey: [...key, "engagement", id] });
        return fileMission(client, r);
      }),
  });
}
