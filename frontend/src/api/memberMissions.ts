import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/missions et /my/missions/:id (app/models/missions_membre.rb) :
// les missions des Food Forest Heroes dans l'Espace Membre, ce que lisent les
// écrans v1 /my/missions, pour MA fiche membre, tous mes hubs (aucun X-Hub-Id).
// Les phrases qui dépendent des données arrivent écrites, dans les clés i18n de
// la v1. Les gestes portés ici : « Ça m'intéresse » et le « +1 » d'une idée ;
// les autres ont leur propre fichier (vie de la mission, équipe, formulaire). Les
// liens `*_href` ne sont plus que les adresses v1, servies sur l'hôte dédié du portail.

export type Libelle = { key: string; label: string };

export type CarteMission = {
  id: number;
  title: string;
  category: Libelle | null;
  status: Libelle;
  first_step: boolean;
  duration: string;
  location: string;
  remote: boolean;
  places: string;
  interested: string | null;
  cover: { url: string; alt: string } | null;
  crest_url: string | null;
};

export type Soutien = { count: number; label: string; voted: boolean; can_vote: boolean };

export type Idee = { id: number; title: string; by: string; category: Libelle | null; vote: Soutien };

export type PasDeQuete = { cle: string; titre: string; aide: string; fait: boolean; action: { libelle: string; lien: string } | null };
export type Quete = { etat: "gagnee" } | { etat: "en_cours"; faits: number; total: number; pas: PasDeQuete[] };

export type LigneDuFil = { kind: string; before: string; mission: { id: number; title: string }; after: string; quote: string | null; date: string };

export type MissionsMembre = {
  admin: boolean;
  q: string;
  category: string | null;
  categories: Libelle[];
  links: { journey: string; propose: string; positioning: string; welcome: string | null; new: string | null };
  quest: Quete | null;
  for_you: { complete: boolean; missions: CarteMission[] } | null;
  open: CarteMission[];
  filled: CarteMission[];
  completed: CarteMission[];
  archived: CarteMission[];
  proposals: Idee[];
  week: {
    heroes_of_month: { hub_id: number; title: string; open: boolean; vote_call: string | null; vote_href: string | null; winners: string[] }[];
    challenge: { title: string; text: string; percent: number };
    feed: LigneDuFil[];
  };
};

export type Personne = { id: number; name: string; initials: string; avatar_url: string | null };

export type Mission = {
  id: number;
  title: string;
  admin: boolean;
  hub_id: number;
  can_complete: boolean;
  member_visible: boolean;
  status: Libelle;
  category: Libelle | null;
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
    items: { id: number; can_delete: boolean; author: Omit<Personne, "id"> & { id?: number }; date: string; body_html: string; photo_url: string | null }[];
  };
  details: { duration: string; location: string; remote: boolean; places: string; envelope: string | null };
  referent: (Personne & { href: string }) | null;
  proposal: { by: string; vote: Soutien; decision_note: string | null; can_decide: boolean } | null;
  crest_url: string | null;
  // La part de l'admin (`missions/_crest`) : l'état de la génération, la clé Magnific posée ou non.
  crest: { status: "pending" | "failed" | null; error: string | null; configured: boolean; attached: boolean } | null;
  team: {
    places: string;
    manage_href: string | null;
    heroes: (Personne & { assignment_id: number; can_thank: boolean; can_remove: boolean; active: boolean; status: string; mentor: string | null; thank_href: string | null; thank_label: string })[];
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
  interest: { open: boolean; can_act: boolean; mine: { note: string } | null; items: (Personne & { note: string | null })[] } | null;
};

const cle = ["member-missions"] as const;

export function useMissionsMembre(q: string, category: string) {
  const params = new URLSearchParams();
  if (q) params.set("q", q);
  if (category) params.set("category", category);
  const query = params.toString();
  return useQuery<MissionsMembre>({
    queryKey: [...cle, "list", q, category],
    queryFn: ({ signal }) => api<{ member_missions: MissionsMembre }>(`/my/missions${query ? `?${query}` : ""}`, { signal }).then((r) => r.member_missions),
    placeholderData: keepPreviousData,
  });
}

export function useMissionMembre(id: string) {
  return useQuery<Mission>({
    queryKey: [...cle, "one", id],
    queryFn: ({ signal }) => api<{ member_mission: Mission }>(`/my/missions/${id}`, { signal }).then((r) => r.member_mission),
    // L'écusson en cours de création apparaît d'ici une minute : la page le relit toute seule.
    refetchInterval: (q) => (q.state.data?.crest?.status === "pending" ? 10_000 : false),
  });
}

type Geste = { geste: "interest"; note: string } | { geste: "withdraw" } | { geste: "vote" } | { geste: "unvote" };
export type Reponse = { mission: Mission; notice: string };

// Les gestes du membre : la réponse est la mission relue, et la phrase de la v1.
export function useGesteMission(id: number) {
  const client = useQueryClient();
  return useMutation<Reponse, Error, Geste>({
    mutationFn: (g) => {
      const chemin = g.geste === "interest" || g.geste === "withdraw" ? "interest" : "vote";
      const method = g.geste === "interest" || g.geste === "vote" ? "POST" : "DELETE";
      const body = g.geste === "interest" ? { note: g.note } : undefined;
      return api<{ member_mission: Mission; notice: string }>(`/my/missions/${id}/${chemin}`, { method, body }).then((r) => ({
        mission: r.member_mission,
        notice: r.notice,
      }));
    },
    onSuccess: ({ mission }) => {
      client.setQueryData([...cle, "one", String(id)], mission);
      void client.invalidateQueries({ queryKey: [...cle, "list"] });
    },
  });
}

// ── « Mon parcours » (GET /my/missions/journey, PATCH /my/missions/week) ─────
// app/models/parcours_du_hero.rb : le niveau, le compteur, « Ma semaine », les
// mercis, les badges, les écussons et les missions vécues. Page personnelle.

export type Parcours = {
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

const cleParcours = [...cle, "journey"];

export function useParcours() {
  return useQuery<Parcours>({
    queryKey: cleParcours,
    queryFn: ({ signal }) => api<{ member_journey: Parcours }>("/my/missions/journey", { signal }).then((r) => r.member_journey),
  });
}

export function useMaSemaine() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: { week_intention: string; heroes_weekly_email: boolean }) =>
      api<{ member_journey: Parcours; notice: string }>("/my/missions/week", { method: "PATCH", body: corps }),
    onSuccess: (r) => client.setQueryData(cleParcours, r.member_journey),
  });
}

// ── « Proposer une mission » (GET /my/missions/proposal, POST /my/missions/proposals)
// et « Mon positionnement » (GET/PATCH /my/missions/positioning) ─────────────
// app/models/ecrire_aux_missions.rb : les choix et les phrases de la v1.

export type Choix = { cle: string; libelle: string };

export type FormulaireIdee = { hubs: { id: number; nom: string }[]; chantiers: Choix[]; durees: Choix[]; intro: string };

export type IdeeAEnvoyer = { title: string; description: string; category: string | null; duration_kind: string; hub_id?: number };

export function useFormulaireIdee() {
  return useQuery<FormulaireIdee>({
    queryKey: [...cle, "proposal"],
    queryFn: ({ signal }) => api<{ member_mission_proposal: FormulaireIdee }>("/my/missions/proposal", { signal }).then((r) => r.member_mission_proposal),
  });
}

export function useProposerIdee() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: IdeeAEnvoyer) => api<{ id: number; lien: string; notice: string }>("/my/missions/proposals", { method: "POST", body: corps }),
    onSuccess: () => void client.invalidateQueries({ queryKey: [...cle, "list"] }),
  });
}

export type Positionnement = {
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
  choix: { paths: Choix[]; chantiers: Choix[]; times: Choix[]; durations: Choix[] };
};

export type PositionnementAEnvoyer = Pick<Positionnement, "path" | "chantiers" | "time" | "duration" | "location" | "profession" | "attracted" | "contributions" | "message" | "hero_alerts">;

const clePositionnement = [...cle, "positioning"];

export function usePositionnement() {
  return useQuery<Positionnement>({
    queryKey: clePositionnement,
    queryFn: ({ signal }) => api<{ member_positioning: Positionnement }>("/my/missions/positioning", { signal }).then((r) => r.member_positioning),
    staleTime: Infinity,
  });
}

// « Pour toi » se lit sur la liste : elle est relue après un enregistrement.
export function useEnregistrerPositionnement() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: PositionnementAEnvoyer) =>
      api<{ member_positioning: Positionnement; notice: string; lien: string }>("/my/missions/positioning", { method: "PATCH", body: corps }),
    onSuccess: (r) => {
      client.setQueryData(clePositionnement, r.member_positioning);
      void client.invalidateQueries({ queryKey: [...cle, "list"] });
    },
  });
}
