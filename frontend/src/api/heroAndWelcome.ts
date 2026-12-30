import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Person } from "./memberMissions";

// Le Hero du mois et la quête du Welcome Day (v2), côté Espace Membre :
// GET/POST /api/v1/my/missions/hero-month (app/controllers/api/v1/my_hero_month_controller.rb)
// et GET /api/v1/my/missions/welcome, POST /my/missions/welcome/:id/met
// (my_welcome_day_controller.rb). Les phrases arrivent écrites, dans les clés
// i18n de la v1 ; les règles (du 1er au 7, une voix, pas pour soi, admins seuls)
// sont celles du serveur.

const key = ["member-missions"] as const;

export type HeroCandidate = Person & { you: boolean; voted: boolean };

export type HeroOfTheMonth = {
  hub: { id: number; name: string };
  hubs: { id: number; name: string }[];
  title: string;
  intro: string;
  open: boolean;
  can_vote: boolean;
  rules: string;
  no_candidates: string | null;
  candidates: HeroCandidate[];
  winners: string[];
  winner_hint: string;
  no_winner: string;
  next_vote: string;
};

export function useHeroOfTheMonth(hubId: string) {
  return useQuery<HeroOfTheMonth>({
    queryKey: [...key, "hero-month", hubId],
    queryFn: ({ signal }) =>
      api<{ hero_month: HeroOfTheMonth }>(`/my/missions/hero-month${hubId ? `?hub_id=${encodeURIComponent(hubId)}` : ""}`, { signal }).then((r) => r.hero_month),
    placeholderData: (previous) => previous,
  });
}

// `hubKey` : le hub tel que l'adresse le porte ("" s'il est absent), la clé que useHeroDuMois lit.
export function useVoteHero(hubId: number, hubKey: string) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (candidateId: number) =>
      api<{ hero_month: HeroOfTheMonth; notice: string }>("/my/missions/hero-month", { method: "POST", body: { hub_id: hubId, candidate_id: candidateId } }),
    onSuccess: (r) => {
      client.setQueryData([...key, "hero-month", hubKey], r.hero_month);
      void client.invalidateQueries({ queryKey: [...key, "hero-month"] });
    },
  });
}

export type QuestMember = Person & {
  complete: boolean;
  can_meet: boolean;
  steps: { key: "profile" | "interest" | "met"; label: string; done: boolean }[];
};

export type WelcomeDayQuest = {
  q: string;
  title: string;
  intro: string;
  search: string;
  met_button: string;
  badge_name: string;
  members: QuestMember[];
};

export function useWelcomeDayQuest(q: string) {
  return useQuery<WelcomeDayQuest>({
    queryKey: [...key, "welcome", q],
    queryFn: ({ signal }) =>
      api<{ welcome_day: WelcomeDayQuest }>(`/my/missions/welcome${q ? `?q=${encodeURIComponent(q)}` : ""}`, { signal }).then((r) => r.welcome_day),
    placeholderData: (previous) => previous,
  });
}

export function usePointerMeeting(q: string) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (memberId: number) =>
      api<{ welcome_day: WelcomeDayQuest; notice: string }>(`/my/missions/welcome/${memberId}/met${q ? `?q=${encodeURIComponent(q)}` : ""}`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData([...key, "welcome", q], r.welcome_day);
      // La quête se relit aussi sur l'accueil et la liste des missions.
      void client.invalidateQueries({ queryKey: [...key, "list"] });
    },
  });
}
