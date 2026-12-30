import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/missions et /my/missions/:id (app/models/missions_membre.rb) :
// les missions des Food Forest Heroes dans l'Espace Membre, ce que lisent les
// écrans v1 /my/missions, pour MA fiche membre, tous mes hubs (aucun X-Hub-Id).
// Les phrases qui dépendent des données arrivent écrites, dans les clés i18n de
// la v1. Les gestes portés ici : « Ça m'intéresse » et le « +1 » d'une idée ;
// les autres ont leur propre fichier (vie de la mission, équipe, formulaire). Les
// liens `*_href` ne sont plus que les adresses v1, servies sur l'hôte dédié du portail.

export type Label = { key: string; label: string };

export type MissionCard = {
  id: number;
  title: string;
  category: Label | null;
  status: Label;
  first_step: boolean;
  duration: string;
  location: string;
  remote: boolean;
  places: string;
  interested: string | null;
  cover: { url: string; alt: string } | null;
  crest_url: string | null;
};

export type Support = { count: number; label: string; voted: boolean; can_vote: boolean };

export type Idea = { id: number; title: string; by: string; category: Label | null; vote: Support };

export type QuestNot = { cle: string; titre: string; aide: string; fait: boolean; action: { libelle: string; lien: string } | null };
export type Quest = { etat: "gagnee" } | { etat: "en_cours"; faits: number; total: number; pas: QuestNot[] };

export type ThreadRow = { kind: string; before: string; mission: { id: number; title: string }; after: string; quote: string | null; date: string };

export type MissionsMember = {
  admin: boolean;
  q: string;
  category: string | null;
  categories: Label[];
  links: { journey: string; propose: string; positioning: string; welcome: string | null; new: string | null };
  quest: Quest | null;
  for_you: { complete: boolean; missions: MissionCard[] } | null;
  open: MissionCard[];
  filled: MissionCard[];
  completed: MissionCard[];
  archived: MissionCard[];
  proposals: Idea[];
  week: {
    heroes_of_month: { hub_id: number; title: string; open: boolean; vote_call: string | null; vote_href: string | null; winners: string[] }[];
    challenge: { title: string; text: string; percent: number };
    feed: ThreadRow[];
  };
};

export type Person = { id: number; name: string; initials: string; avatar_url: string | null };

export type Mission = {
  id: number;
  title: string;
  admin: boolean;
  hub_id: number;
  can_complete: boolean;
  member_visible: boolean;
  status: Label;
  category: Label | null;
  first_step: boolean;
  v1_href: string;
  accomplished: { title: string; thanks: string | null } | null;
  assignment: {
    state: "pending" | "active";
    engagement_href: string;
    manage_href: string;
    welcome: string;
    project: { name: string; href: string } | null;
    referent: string;
    mentor: string | null;
    renewal_due: boolean;
    paused_until: string | null;
    active: boolean;
    paused: boolean;
    can_act: boolean;
    pause_min: string;
    pause_max: string;
    pause_default: string;
  } | null;
  photos: { url: string; caption: string | null; alt: string }[];
  description_html: string;
  outcomes: { title: string; achieved: boolean }[];
  indicators: { name: string; value: string; unit: string | null; percent: number | null }[];
  updates: {
    can_post: boolean;
    post_href: string;
    can_act: boolean;
    prompt: string;
    photo_types: string[];
    photo_max_bytes: number;
    items: { id: number; can_delete: boolean; author: Omit<Person, "id"> & { id?: number }; date: string; body_html: string; photo_url: string | null }[];
  };
  details: { duration: string; location: string; remote: boolean; places: string; envelope: string | null };
  referent: (Person & { href: string }) | null;
  proposal: { by: string; vote: Support; decision_note: string | null; can_decide: boolean } | null;
  crest_url: string | null;
  // La part de l'admin (`missions/_crest`) : l'état de la génération, la clé Magnific posée ou non.
  crest: { status: "pending" | "failed" | null; error: string | null; configured: boolean; attached: boolean } | null;
  team: {
    places: string;
    manage_href: string | null;
    heroes: (Person & { assignment_id: number; can_thank: boolean; can_remove: boolean; active: boolean; status: string; mentor: string | null; thank_href: string | null; thank_label: string })[];
    thanks_count: number;
    thanks: { line: string; note: string | null }[];
    past: { name: string; line: string; removal_reason: string | null; handover_note: string | null }[];
  } | null;
  sown: {
    any: boolean;
    empty_text: string | null;
    total_hours: string | null;
    total_semos: string | null;
    sowers: string | null;
    detail_caption: string | null;
    detail: { name: string | null; hours: string; semos: string; dates: string }[];
    envelope: { text: string; percent: number; over: boolean } | null;
    review_href: string | null;
  } | null;
  interest: { open: boolean; can_act: boolean; mine: { note: string } | null; items: (Person & { note: string | null })[] } | null;
};

const key = ["member-missions"] as const;

export function useMissionsMember(q: string, category: string) {
  const params = new URLSearchParams();
  if (q) params.set("q", q);
  if (category) params.set("category", category);
  const query = params.toString();
  return useQuery<MissionsMember>({
    queryKey: [...key, "list", q, category],
    queryFn: ({ signal }) => api<{ member_missions: MissionsMember }>(`/my/missions${query ? `?${query}` : ""}`, { signal }).then((r) => r.member_missions),
    placeholderData: keepPreviousData,
  });
}

export function useMissionMember(id: string) {
  return useQuery<Mission>({
    queryKey: [...key, "one", id],
    queryFn: ({ signal }) => api<{ member_mission: Mission }>(`/my/missions/${id}`, { signal }).then((r) => r.member_mission),
    // L'écusson en cours de création apparaît d'ici une minute : la page le relit toute seule.
    refetchInterval: (q) => (q.state.data?.crest?.status === "pending" ? 10_000 : false),
  });
}

type Action = { geste: "interest"; note: string } | { geste: "withdraw" } | { geste: "vote" } | { geste: "unvote" };
export type Answer = { mission: Mission; notice: string };

// Les gestes du membre : la réponse est la mission relue, et la phrase de la v1.
export function useMissionAction(id: number) {
  const client = useQueryClient();
  return useMutation<Answer, Error, Action>({
    mutationFn: (g) => {
      const path = g.geste === "interest" || g.geste === "withdraw" ? "interest" : "vote";
      const method = g.geste === "interest" || g.geste === "vote" ? "POST" : "DELETE";
      const body = g.geste === "interest" ? { note: g.note } : undefined;
      return api<{ member_mission: Mission; notice: string }>(`/my/missions/${id}/${path}`, { method, body }).then((r) => ({
        mission: r.member_mission,
        notice: r.notice,
      }));
    },
    onSuccess: ({ mission }) => {
      client.setQueryData([...key, "one", String(id)], mission);
      void client.invalidateQueries({ queryKey: [...key, "list"] });
    },
  });
}

// ── « Mon parcours » (GET /my/missions/journey, PATCH /my/missions/week) ─────
// app/models/parcours_du_hero.rb : le niveau, le compteur, « Ma semaine », les
// mercis, les badges, les écussons et les missions vécues. Page personnelle.

export type Journey = {
  niveau: { cle: string | null; nom: string; texte: string };
  niveaux: { cle: string; nom: string; atteint: boolean }[];
  prochain: string | null;
  compteur: { nombre: number; libelle: string; aide: string };
  semaine: { intention: string | null; email_du_lundi: boolean };
  mercis: { total: number; lignes: { texte: string; note: string | null }[] };
  badges: { gagnes: number; total: number; liste: { cle: string; nom: string; comment: string; gagne: boolean; le: string | null }[] };
  ecussons: { mission_id: number; titre: string; alt: string; image: string }[];
  missions: { id: number; titre: string; periode: string }[];
  prive: string;
};

const journeyKey = [...key, "journey"];

export function useJourney() {
  return useQuery<Journey>({
    queryKey: journeyKey,
    queryFn: ({ signal }) => api<{ member_journey: Journey }>("/my/missions/journey", { signal }).then((r) => r.member_journey),
  });
}

export function useMyWeek() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: { week_intention: string; heroes_weekly_email: boolean }) =>
      api<{ member_journey: Journey; notice: string }>("/my/missions/week", { method: "PATCH", body: body }),
    onSuccess: (r) => client.setQueryData(journeyKey, r.member_journey),
  });
}

// ── « Proposer une mission » (GET /my/missions/proposal, POST /my/missions/proposals)
// et « Mon positionnement » (GET/PATCH /my/missions/positioning) ─────────────
// app/models/ecrire_aux_missions.rb : les choix et les phrases de la v1.

export type Choice = { cle: string; libelle: string };

export type IdeaForm = { hubs: { id: number; nom: string }[]; chantiers: Choice[]; durees: Choice[]; intro: string };

export type IdeaToSend = { title: string; description: string; category: string | null; duration_kind: string; hub_id?: number };

export function useIdeaForm() {
  return useQuery<IdeaForm>({
    queryKey: [...key, "proposal"],
    queryFn: ({ signal }) => api<{ member_mission_proposal: IdeaForm }>("/my/missions/proposal", { signal }).then((r) => r.member_mission_proposal),
  });
}

export function useProposeIdea() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: IdeaToSend) => api<{ id: number; lien: string; notice: string }>("/my/missions/proposals", { method: "POST", body: body }),
    onSuccess: () => void client.invalidateQueries({ queryKey: [...key, "list"] }),
  });
}

export type Positioning = {
  path: string | null;
  chantiers: string[];
  time: string | null;
  duration: string | null;
  location: string;
  profession: string;
  attracted: string;
  contributions: string;
  message: string;
  hero_alerts: boolean;
  max_chantiers: number;
  text_limit: number;
  lecture_seule: boolean;
  textes: Record<
    | "intro" | "location" | "location_placeholder" | "profession" | "attracted" | "contributions" | "contributions_placeholder" | "message" | "alerts" | "submit"
    | "path_label" | "chantiers_label" | "time_label" | "duration_label" | "chantiers_hint",
    string
  >;
  choix: { paths: Choice[]; chantiers: Choice[]; times: Choice[]; durations: Choice[] };
};

export type PositioningToSend = Pick<Positioning, "path" | "chantiers" | "time" | "duration" | "location" | "profession" | "attracted" | "contributions" | "message" | "hero_alerts">;

const positioningKey = [...key, "positioning"];

export function usePositioning() {
  return useQuery<Positioning>({
    queryKey: positioningKey,
    queryFn: ({ signal }) => api<{ member_positioning: Positioning }>("/my/missions/positioning", { signal }).then((r) => r.member_positioning),
    staleTime: Infinity,
  });
}

// « Pour toi » se lit sur la liste : elle est relue après un enregistrement.
export function useSavePositioning() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: PositioningToSend) =>
      api<{ member_positioning: Positioning; notice: string; lien: string }>("/my/missions/positioning", { method: "PATCH", body: body }),
    onSuccess: (r) => {
      client.setQueryData(positioningKey, r.member_positioning);
      void client.invalidateQueries({ queryKey: [...key, "list"] });
    },
  });
}
