import { useMutation, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";
import type { Mission } from "./memberMissions";

// La vie d'une mission des Food Forest Heroes, côté membre
// (app/controllers/api/v1/my_mission_life_controller.rb) : les nouvelles, la
// pause, « Je continue », le relais, le retrait d'un Hero, « Mission
// accomplie » et l'écusson (admins), et les mercis. Chaque geste rend la mission relue comme
// l'écran la lit (`member_mission`) et la phrase de la v1 (`notice`).

export type LifeAction =
  | { gesture: "nouvelle"; body: string; photo?: string }
  | { gesture: "supprimer_nouvelle"; id: number }
  | { gesture: "pause"; until: string }
  | { gesture: "reprendre" }
  | { gesture: "renouveler" }
  | { gesture: "relais"; note: string }
  | { gesture: "retirer"; assignmentId: number; reason: string }
  | { gesture: "accomplir" }
  | { gesture: "ecusson" }
  | { gesture: "remercier"; toMemberId: number; note: string };

export type LifeAnswer = { mission: Mission; notice: string };

function query(id: number, g: LifeAction): { path: string; method: "POST" | "DELETE"; body?: unknown } {
  const base = `/my/missions/${id}`;
  switch (g.gesture) {
    case "nouvelle":
      return { path: `${base}/updates`, method: "POST", body: { body: g.body, ...(g.photo ? { photo: g.photo } : {}) } };
    case "supprimer_nouvelle":
      return { path: `${base}/updates/${g.id}`, method: "DELETE" };
    case "pause":
      return { path: `${base}/pause`, method: "POST", body: { until: g.until } };
    case "reprendre":
      return { path: `${base}/pause`, method: "DELETE" };
    case "renouveler":
      return { path: `${base}/renew`, method: "POST" };
    case "relais":
      return { path: `${base}/handover`, method: "POST", body: { handover_note: g.note } };
    case "retirer":
      return { path: `${base}/assignments/${g.assignmentId}/remove`, method: "POST", body: { reason: g.reason } };
    case "accomplir":
      return { path: `${base}/complete`, method: "POST" };
    case "ecusson":
      return { path: `${base}/crest`, method: "POST" };
    case "remercier":
      return { path: `${base}/thanks`, method: "POST", body: { to_member_id: g.toMemberId, note: g.note } };
  }
}

export function useLifeAction(id: number) {
  const client = useQueryClient();
  return useMutation<LifeAnswer, Error, LifeAction>({
    mutationFn: (g) => {
      const { path, method, body } = query(id, g);
      return api<{ member_mission: Mission; notice: string }>(path, { method, body }).then((r) => ({ mission: r.member_mission, notice: r.notice }));
    },
    // Un `crest_failed` (422) a écrit l'échec sur la mission : on la relit pour que la carte
    // de l'écusson le montre.
    onError: (e, g) => {
      if (g.gesture === "ecusson" && e instanceof ApiError && e.code === "crest_failed") {
        void client.invalidateQueries({ queryKey: ["member-missions", "one", String(id)] });
      }
    },
    onSuccess: ({ mission }) => {
      client.setQueryData(["member-missions", "one", String(id)], mission);
      // La liste, le parcours (mercis, missions vécues) et l'herbier en dépendent.
      void client.invalidateQueries({ queryKey: ["member-missions", "list"] });
      void client.invalidateQueries({ queryKey: ["member-missions", "journey"] });
      // L'écran « Gérer » lit l'équipe : un Hero retiré ou une mission accomplie la change.
      void client.invalidateQueries({ queryKey: ["member-missions", "team", String(id)] });
    },
  });
}
