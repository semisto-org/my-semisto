import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/agenda, tous hubs fusionnés (app/models/personal_agenda.rb).

export type Event = {
  id: number;
  title: string;
  starts_at: string;
  ends_at: string | null;
  all_day: boolean;
  location: string | null;
  cancelled: boolean;
  project: string;
  project_id: number;
  archived: boolean;
  hub_id: number;
  pole: string;
  organizers: string[];
  participants: number;
  // Organizers and participants, without duplicates (#381): the « +N » of the avatars.
  people_count: number;
  // Their names, organizers first, without duplicates: the faces of the week tile. Absent on older payloads.
  people?: string[];
  mine: boolean;
  organizes: boolean;
  openable: boolean;
  website_url: string | null;
  // True when this person writes in the event's project (the same door as « Modifier »).
  // The week grid is draggable only then. Absent on older payloads: not draggable.
  can_write?: boolean;
  // L'événement a lieu en ce moment (v1 `ScheduleEntry#ongoing?`). Jamais une journée entière.
  in_progress: boolean;
  // The meeting was started and not finished (`meeting_running?`), even all-day
  // or before its planned window. Distinct from `in_progress`.
  in_progress_meeting?: boolean;
  // Marked over before its planned end.
  ended?: boolean;
  // The meeting's video link, only while it can be joined and for an event the reader may open.
  video_url?: string | null;
  // Accepted from an email, it is no event of the hub: its door is the conversation it came in.
  mail_url?: string | null;
};

// A meeting accepted from an email of the Mail space (`MailAgenda`).
export type AgendaInvitation = {
  id: number;
  title: string | null;
  starts_at: string;
  ends_at: string;
  all_day: boolean;
  location: string | null;
  video_url: string | null;
  organizer: string | null;
  attempt: boolean;
  hub_id: number;
  mailbox: string;
  personal: boolean;
  // null once its email is gone.
  url: string | null;
};
export type UpcomingInvitations = Record<"this_week" | "next_week" | "later", (AgendaInvitation & { day: string })[]>;

// Une entrée de « À venir » : l'événement, et le jour sous lequel il s'annonce (un événement
// commencé hier et encore en cours s'annonce aujourd'hui).
export type UpcomingEvent = Event & { day: string };
export type Upcoming = { this_week: UpcomingEvent[]; next_week: UpcomingEvent[]; later: UpcomingEvent[] };

// Une tâche datée (couche optionnelle), d'un projet actif où j'ai un rôle.
export type DatedTask = { id: number; title: string; due_on: string; project: string; project_id: number; hub_id: number; pole: string };

// Le flux iCal d'un hub, sous les filtres de l'écran. `poles` : clé de pastille -> identifiant du pôle chez ce hub.
export type Subscription = { hub_id: number; hub: string; url: string; poles: Record<string, string> };

export type Poster = "events" | "tasks" | "events_tasks";

export type PoleCaption = { key: string; label: string; color: string };
export type Leave = { hub_id: number; from: string; until: string; label: string | null };
export type Birthday = { date: string; name: string };

export type Agenda = {
  start: string;
  finish: string;
  scope: "all" | "mine";
  show: Poster;
  date: string;
  // True for a `periode=annee` read (the year view). Absent on older payloads.
  year?: boolean;
  person_id: number | null;
  q: string | null;
  favorites: boolean;
  hubs: { id: number; name: string }[];
  poles: PoleCaption[];
  events: Event[];
  tasks: DatedTask[];
  holidays: Leave[];
  birthdays: Birthday[];
  // Les événements de la période sans aucun filtre serveur : `total - evenements.length` est ce que la vue cache.
  total: number;
  upcoming: Upcoming;
  // Absent on older payloads.
  invitations?: AgendaInvitation[];
  upcoming_invitations?: UpcomingInvitations;
  subscriptions: Subscription[];
};

// An invitation takes its place among the events. Its id is negative: it never
// meets that of an event, and each date of a series has its own.
function asEvent(i: AgendaInvitation, rank: number): Event {
  const { organizer, attempt, mailbox, personal, url, ...rest } = i;
  return {
    ...rest,
    id: -(rank + 1),
    title: `${i.title ?? "Invitation"}${attempt ? " (peut-être)" : ""}`,
    cancelled: false,
    project: personal ? "Invitation, ma boîte" : `Invitation, boîte ${mailbox}`,
    project_id: 0,
    archived: false,
    pole: "transversal",
    organizers: organizer ? [organizer] : [],
    participants: 0,
    people_count: 0,
    mine: personal,
    organizes: false,
    openable: false,
    website_url: null,
    in_progress: !i.all_day && new Date(i.starts_at) <= new Date() && new Date() < new Date(i.ends_at),
    mail_url: url,
  };
}

const byStart = (a: Event, b: Event) => new Date(a.starts_at).getTime() - new Date(b.starts_at).getTime() || a.id - b.id;

export function withInvitations(agenda: Agenda): Agenda {
  const { invitations = [], upcoming_invitations: next } = agenda;
  const group = (key: keyof Upcoming) => (next?.[key].length ? [...agenda.upcoming[key], ...next[key].map((i, rank) => ({ ...asEvent(i, rank), day: i.day }))].sort((a, b) => a.day.localeCompare(b.day) || byStart(a, b)) : agenda.upcoming[key]);
  if (invitations.length === 0 && !Object.values(next ?? {}).some((g) => g.length > 0)) return agenda;
  return {
    ...agenda,
    events: [...agenda.events, ...invitations.map(asEvent)].sort(byStart),
    total: agenda.total + invitations.length,
    upcoming: { this_week: group("this_week"), next_week: group("next_week"), later: group("later") },
  };
}

// Les filtres de la requête (adresse de l'écran et paramètres de l'API).
export type AgendaFilters = {
  scope: "all" | "mine";
  show: Poster | null;
  person: string | null;
  q: string | null;
  projects: number[];
  favorites: boolean;
};

export const WITHOUT_FILTER: AgendaFilters = { scope: "all", show: null, person: null, q: null, projects: [], favorites: false };

// What a drag writes: Brussels wall times for PATCH, offset-aware instants for the cache.
export type EventSchedules = {
  id: number;
  hubId: number;
  all_day: boolean;
  starts_at: string;
  ends_at: string;
  cacheStarts: string;
  cacheEnds: string | null;
};

function setSchedules<T extends Event>(e: T, h: EventSchedules): T {
  if (e.id !== h.id) return e;
  return { ...e, starts_at: h.cacheStarts, ends_at: h.cacheEnds, all_day: h.all_day };
}

// Optimistic agenda: the moved event keeps its duration everywhere the week is read.
export function agendaAfterMove(agenda: Agenda, h: EventSchedules): Agenda {
  return {
    ...agenda,
    events: agenda.events.map((e) => setSchedules(e, h)),
    upcoming: {
      this_week: agenda.upcoming.this_week.map((e) => setSchedules(e, h)),
      next_week: agenda.upcoming.next_week.map((e) => setSchedules(e, h)),
      later: agenda.upcoming.later.map((e) => setSchedules(e, h)),
    },
  };
}

export type FilterProject = { id: number; name: string; hub_id: number; pole: string; archived: boolean; favorite: boolean };
export type ChoiceFilters = { people: { id: number; name: string }[]; projects: FilterProject[] };

export function useAgenda(start: string, end: string, f: AgendaFilters, year = false) {
  // L'ordre des trois premiers paramètres ne bouge pas ; les filtres s'ajoutent à la suite.
  const query = new URLSearchParams({ start: start, end: end, scope: f.scope });
  // The year view: the whole civil year, events only, without recurring occurrences (the API imposes `show`).
  if (year) query.set("period", "year");
  else if (f.show) query.set("show", f.show);
  if (f.person) query.set("person_id", f.person);
  if (f.q) query.set("q", f.q);
  for (const id of f.projects) query.append("project_ids[]", String(id));
  if (f.favorites) query.set("starred", "1");
  const address = query.toString().replace(/%5B%5D/g, "[]");
  return useQuery<Agenda>({
    queryKey: ["agenda", address],
    queryFn: ({ signal }) => api<{ agenda: Agenda }>(`/agenda?${address}`, { signal }).then((r) => r.agenda),
    select: withInvitations,
    // En changeant de semaine, l'ancienne reste affichée le temps que la suivante arrive.
    placeholderData: (previous: Agenda | undefined) => previous,
  });
}

// Les personnes de mes hubs et les projets que je lis : de quoi choisir un filtre.
export function useAgendaFilters() {
  return useQuery<ChoiceFilters>({
    queryKey: ["agenda", "filtres"],
    queryFn: ({ signal }) => api<{ filters: ChoiceFilters }>("/agenda/filters", { signal }).then((r) => r.filters),
    staleTime: 5 * 60_000,
  });
}
