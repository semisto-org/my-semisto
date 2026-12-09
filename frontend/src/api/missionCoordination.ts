import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Mission } from "./memberMissions";

// La coordination d'une mission des Food Forest Heroes (v2), côté admin du hub,
// référent et Hero : créer et corriger (app/controllers/api/v1/my_mission_admin_controller.rb),
// trancher une idée, l'équipe, les heures et l'enveloppe, l'engagement
// (my_mission_team_controller.rb). Les phrases arrivent écrites, dans les clés
// i18n de la v1. Chaque geste rend la mission relue : l'écran de la mission
// n'a rien à recharger.

const cle = ["member-missions"] as const;

type Libelle = { key: string; label: string };
export type PersonneDeMission = { id: number; name: string };

export type LigneResultat = { id?: number; title: string; achieved: boolean };
export type LigneIndicateur = { id?: number; name: string; unit: string; target: number | null; value: number };
export type LignePhoto = { id: number; caption: string; url: string };

export type ValeursMission = {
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
  outcomes: Required<LigneResultat>[];
  indicators: Required<LigneIndicateur>[];
  photos: LignePhoto[];
};

export type FormulaireMission = {
  mission: ValeursMission;
  hubs: { id: number; name: string }[];
  candidates: (PersonneDeMission & { hub_id: number })[];
  default_referents: Record<string, PersonneDeMission | null>;
  statuses: Libelle[];
  categories: Libelle[];
  duration_kinds: Libelle[];
  location_kinds: Libelle[];
  limits: { max_photos: number; places: number };
};

// Ce que l'écran envoie : les listes remplacent les listes ; une photo nouvelle
// porte `image`, le `signed_id` de son envoi direct.
export type CorpsMission = {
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
    outcomes: LigneResultat[];
    indicators: { id?: number; name: string; unit: string; target: string | null; value: string }[];
    photos: { id?: number; caption: string; image?: string }[];
  };
  default_referent: boolean;
};

export type Reponse = { mission: Mission; notice: string };

export function useFormulaireMission(id: string | null) {
  return useQuery<FormulaireMission>({
    queryKey: [...cle, "form", id ?? "new"],
    queryFn: ({ signal }) =>
      api<{ mission_form: FormulaireMission }>(id ? `/my/missions/${id}/form` : "/my/missions/new/form", { signal }).then((r) => r.mission_form),
    // Un formulaire ouvert est relu à chaque visite : on ne ressert pas un état périmé.
    gcTime: 0,
  });
}

function rangerMission(client: ReturnType<typeof useQueryClient>, r: { member_mission: Mission; notice: string }): Reponse {
  client.setQueryData([...cle, "one", String(r.member_mission.id)], r.member_mission);
  void client.invalidateQueries({ queryKey: [...cle, "list"] });
  return { mission: r.member_mission, notice: r.notice };
}

export function useEnregistrerMission(id: string | null) {
  const client = useQueryClient();
  return useMutation<Reponse, Error, CorpsMission>({
    mutationFn: (corps) =>
      api<{ member_mission: Mission; notice: string }>(id ? `/my/missions/${id}` : "/my/missions", { method: id ? "PATCH" : "POST", body: corps }).then((r) => {
        void client.invalidateQueries({ queryKey: [...cle, "team", String(r.member_mission.id)] });
        return rangerMission(client, r);
      }),
  });
}

export function useDecisionIdee(id: number) {
  const client = useQueryClient();
  return useMutation<Reponse, Error, { decision: "accept" | "decline"; note: string }>({
    mutationFn: ({ decision, note }) =>
      api<{ member_mission: Mission; notice: string }>(`/my/missions/${id}/${decision}`, { method: "POST", body: { note } }).then((r) => {
        void client.invalidateQueries({ queryKey: [...cle, "team", String(id)] });
        return rangerMission(client, r);
      }),
  });
}

// ── L'équipe, les heures, l'enveloppe ───────────────────────────────────────

export type EquipeDeMission = {
  mission: { id: number; title: string; role: boolean; project: { id: number; name: string } | null };
  admin: boolean;
  can_review: boolean;
  places: number;
  free_places: number;
  team: { id: number; status: "pending" | "active"; member: PersonneDeMission }[];
  candidates?: PersonneDeMission[];
  projects?: { id: number; name: string }[];
  hours?: {
    envelope: number | null;
    envelope_label: string;
    only_enlarge: boolean;
    flags: { id: number; who: string | null; line: string | null; own: boolean; own_text: string }[];
  };
};

export function useEquipeMission(id: string) {
  return useQuery<EquipeDeMission>({
    queryKey: [...cle, "team", id],
    queryFn: ({ signal }) => api<{ mission_team: EquipeDeMission }>(`/my/missions/${id}/team`, { signal }).then((r) => r.mission_team),
  });
}

export type GesteEquipe =
  | { geste: "assign"; member_id: number }
  | { geste: "unassign"; assignment_id: number }
  | { geste: "project"; project_id: number }
  | { geste: "create_project" }
  | { geste: "clear_flag"; flag_id: number }
  | { geste: "envelope"; hours_envelope: string };

export function useGesteEquipe(id: string) {
  const client = useQueryClient();
  return useMutation<Reponse, Error, GesteEquipe>({
    mutationFn: async (g) => {
      const base = `/my/missions/${id}`;
      const [chemin, method, body] = ((): [string, "POST" | "DELETE" | "PATCH", unknown] => {
        switch (g.geste) {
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
      const r = await api<{ member_mission: Mission; mission_team: EquipeDeMission; notice: string }>(chemin, { method, body });
      client.setQueryData([...cle, "team", id], r.mission_team);
      return rangerMission(client, r);
    },
  });
}

// ── L'engagement ────────────────────────────────────────────────────────────

export type Engagement = {
  mission: { id: number; title: string };
  title: string;
  intro: string;
  note_title: string;
  note: { title: string; text: string }[];
  tick: string;
  state: "pending" | "active";
  accepted: string | null;
};

export function useEngagement(id: string) {
  return useQuery<Engagement>({
    queryKey: [...cle, "engagement", id],
    queryFn: ({ signal }) => api<{ engagement: Engagement }>(`/my/missions/${id}/engagement`, { signal }).then((r) => r.engagement),
  });
}

export function useAccepterEngagement(id: string) {
  const client = useQueryClient();
  return useMutation<Reponse, Error, void>({
    mutationFn: () =>
      api<{ member_mission: Mission; notice: string }>(`/my/missions/${id}/engagement`, { method: "POST", body: { engagement: true } }).then((r) => {
        void client.invalidateQueries({ queryKey: [...cle, "engagement", id] });
        return rangerMission(client, r);
      }),
  });
}
