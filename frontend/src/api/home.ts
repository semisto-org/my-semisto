import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/home, l'accueil unique (app/models/home_page/personal.rb).
// Un bloc sans contenu vaut null : l'écran ne le montre pas.

export type HomeTask = {
  id: number;
  title: string;
  type: string;
  due_on: string | null;
  project: string | null;
  project_id: number | null;
  hub_id: number;
  prioritaire: boolean;
  // A card has no box to tick. Absent on older payloads: a to-do.
  completable?: boolean;
};

// « On t'attend »: `id` is the notification's, its door marks it read.
export type HomeWaiting = {
  id: number;
  kind: "mention" | "task" | "event" | "email" | "mail_review";
  actor: string;
  actor_short: string;
  title: string | null;
  created_at: string;
  hub_id: number;
};

export type HomeMention = {
  id: number;
  actor: string | null;
  recording_id: number | null;
  mail_conversation_id?: number | null;
  mail_review_id?: number | null;
  title: string | null;
  created_at: string;
  hub_id: number;
};

export type HomeEvent = {
  id: number;
  title: string;
  starts_at: string;
  ends_at: string | null;
  all_day: boolean;
  cancelled: boolean;
  location: string | null;
  project: string | null;
  project_id: number | null;
  hub_id: number;
  // The video link (location, or notes with projecto); null when cancelled or marked over. The screen decides when to offer « Rejoindre ».
  video_url: string | null;
  // Null for an all-day event or one without an end.
  duration_minutes: number | null;
  // Registered through the event's form.
  registered: boolean;
  // Marked over before its planned end.
  ended?: boolean;
  has_agenda?: boolean;
  // First names of the others, organizers first (three at most), and how many more.
  people?: string[];
  people_others?: number;
};

// What moved in a project in the last 7 days, by others: at most two items.
export type HomeProjectMove = { kind: "messages" | "todos" | "documents"; count: number; by?: string | null };

export type HomeProject = { id: number; name: string; hub_id: number; evenements: number; dernier: string | null; detail: HomeProjectMove[] };

export type HomeNews = { recording_id: number; titre: string; auteur: string | null; publie_le: string; hub_id: number | null };
// Directory newcomers (ex HubPage): role + commune, Annuaire door.
export type HomeNewcomer = { id: number; name: string; role: string; commune: string | null; hub_id: number };
export type HomeThanks = { note: string; from: string | null; mission_id: number; at: string; hub_id: number };
export type HomePlaybookPage = { recording_id: number; title: string; hub_id: number };

// Next hub events (ex HubPage), soonest first, merged across my hubs.
export type HomeHubEvent = {
  id: number;
  title: string;
  starts_at: string;
  all_day: boolean;
  pole: { key: string; label: string } | null;
  openable: boolean;
  website_url: string | null;
  hub_id: number;
};

// Admins of one hub (ex HubPage), for writing from `/`.
export type HomeHubAdmins = { hub_id: number; name: string; people: { id: number; name: string; me: boolean }[] };
export type HomeActivity = { id: number; name: string; day: string | null };

export type HomeHerbarium = { lived: number };

// Mes Semos on `/` (HomePage::Personal#semos): activate | wallet. Same shape as AccueilMembre.
export type HomeSemos =
  | { state: "activate" }
  | { state: "wallet"; balance_cents: number; month_gain_cents: number; month_gain_reason: string | null };

// Two latest Carnets on `/` (HomePage::Personal#notebooks).
export type HomeNotebook = { id: number; title: string; authors: string | null; cover: string | null; url: string };

export type Home = {
  date: string;
  hubs: { id: number; name: string }[];
  // Directory invite banner (member home rule); null when closed or while impersonating.
  invitation_annuaire: true | null;
  // Garden holder who is not an ASBL member → redirect to /my/designs.
  vers_designs?: true | null;
  agir: {
    messages_non_lus: number;
    messages_directs: number;
    taches_du_jour: HomeTask[];
    taches_pour_aujourdhui: number;
    taches_en_retard: number;
    taches_ouvertes: number;
    autres_taches: number;
    mentions: HomeMention[];
    mentions_non_lues: number;
    waiting: HomeWaiting[];
    waiting_others: number;
  } | null;
  semaine: HomeEvent[] | null;
  projets: { a_bouge: HomeProject[]; total: number } | null;
  hub: {
    news: HomeNews | null;
    welcome: HomeNewcomer[] | null;
    thanks: HomeThanks | null;
    playbook: HomePlaybookPage | null;
    upcoming: HomeHubEvent[] | null;
    admins: HomeHubAdmins[] | null;
  } | null;
  toi: {
    semos: HomeSemos | null;
    notebooks: HomeNotebook[] | null;
    next_activity: HomeActivity | null;
    marketplace_new: number | null;
    herbarium: HomeHerbarium | null;
  } | null;
  // Whom « Écris-nous » writes to, from which hub (null when nobody can be written to).
  feedback: { user_id: number; hub_id: number } | null;
};

export const homeQueryKey = ["home"] as const;

export function useHome() {
  return useQuery({
    queryKey: homeQueryKey,
    queryFn: ({ signal }) => api<{ home: Home }>("/home", { signal }).then((r) => r.home),
    staleTime: 60 * 1000,
  });
}
