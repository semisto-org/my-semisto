import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/agenda, tous hubs fusionnés (app/models/agenda_personnel.rb).

export type Evenement = {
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
  en_cours: boolean;
  // The meeting was started and not finished (`meeting_running?`), even all-day
  // or before its planned window. Distinct from `en_cours`.
  reunion_en_cours?: boolean;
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
  tentative: boolean;
  hub_id: number;
  mailbox: string;
  personal: boolean;
  // null once its email is gone.
  url: string | null;
};
export type UpcomingInvitations = Record<"cette_semaine" | "semaine_prochaine" | "plus_tard", (AgendaInvitation & { jour: string })[]>;

// Une entrée de « À venir » : l'événement, et le jour sous lequel il s'annonce (un événement
// commencé hier et encore en cours s'annonce aujourd'hui).
export type EvenementAVenir = Evenement & { jour: string };
export type AVenir = { cette_semaine: EvenementAVenir[]; semaine_prochaine: EvenementAVenir[]; plus_tard: EvenementAVenir[] };

// Une tâche datée (couche optionnelle), d'un projet actif où j'ai un rôle.
export type TacheDatee = { id: number; title: string; due_on: string; project: string; project_id: number; hub_id: number; pole: string };

// Le flux iCal d'un hub, sous les filtres de l'écran. `poles` : clé de pastille -> identifiant du pôle chez ce hub.
export type Abonnement = { hub_id: number; hub: string; url: string; poles: Record<string, string> };

export type Affiche = "events" | "tasks" | "events_tasks";

export type PoleLegende = { key: string; label: string; color: string };
export type Conge = { hub_id: number; du: string; au: string; label: string | null };
export type Anniversaire = { date: string; name: string };

export type Agenda = {
  debut: string;
  fin: string;
  scope: "tout" | "moi";
  show: Affiche;
  date: string;
  // True for a `periode=annee` read (the year view). Absent on older payloads.
  annee?: boolean;
  personne_id: number | null;
  q: string | null;
  favoris: boolean;
  hubs: { id: number; name: string }[];
  poles: PoleLegende[];
  evenements: Evenement[];
  taches: TacheDatee[];
  conges: Conge[];
  anniversaires: Anniversaire[];
  // Les événements de la période sans aucun filtre serveur : `total - evenements.length` est ce que la vue cache.
  total: number;
  a_venir: AVenir;
  // Absent on older payloads.
  invitations?: AgendaInvitation[];
  invitations_a_venir?: UpcomingInvitations;
  abonnements: Abonnement[];
};

// An invitation takes its place among the events. Its id is negative: it never
// meets that of an event, and each date of a series has its own.
function asEvent(i: AgendaInvitation, rank: number): Evenement {
  const { organizer, tentative, mailbox, personal, url, ...rest } = i;
  return {
    ...rest,
    id: -(rank + 1),
    title: `${i.title ?? "Invitation"}${tentative ? " (peut-être)" : ""}`,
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
    en_cours: !i.all_day && new Date(i.starts_at) <= new Date() && new Date() < new Date(i.ends_at),
    mail_url: url,
  };
}

const byStart = (a: Evenement, b: Evenement) => new Date(a.starts_at).getTime() - new Date(b.starts_at).getTime() || a.id - b.id;

export function withInvitations(agenda: Agenda): Agenda {
  const { invitations = [], invitations_a_venir: next } = agenda;
  const group = (key: keyof AVenir) => (next?.[key].length ? [...agenda.a_venir[key], ...next[key].map((i, rank) => ({ ...asEvent(i, rank), jour: i.jour }))].sort((a, b) => a.jour.localeCompare(b.jour) || byStart(a, b)) : agenda.a_venir[key]);
  if (invitations.length === 0 && !Object.values(next ?? {}).some((g) => g.length > 0)) return agenda;
  return {
    ...agenda,
    evenements: [...agenda.evenements, ...invitations.map(asEvent)].sort(byStart),
    total: agenda.total + invitations.length,
    a_venir: { cette_semaine: group("cette_semaine"), semaine_prochaine: group("semaine_prochaine"), plus_tard: group("plus_tard") },
  };
}

// Les filtres de la requête (adresse de l'écran et paramètres de l'API).
export type FiltresAgenda = {
  scope: "tout" | "moi";
  show: Affiche | null;
  personne: string | null;
  q: string | null;
  projets: number[];
  favoris: boolean;
};

export const SANS_FILTRE: FiltresAgenda = { scope: "tout", show: null, personne: null, q: null, projets: [], favoris: false };

// What a drag writes: Brussels wall times for PATCH, offset-aware instants for the cache.
export type HorairesEvenement = {
  id: number;
  hubId: number;
  all_day: boolean;
  starts_at: string;
  ends_at: string;
  cacheStarts: string;
  cacheEnds: string | null;
};

function poserHoraires<T extends Evenement>(e: T, h: HorairesEvenement): T {
  if (e.id !== h.id) return e;
  return { ...e, starts_at: h.cacheStarts, ends_at: h.cacheEnds, all_day: h.all_day };
}

// Optimistic agenda: the moved event keeps its duration everywhere the week is read.
export function agendaApresDeplacement(agenda: Agenda, h: HorairesEvenement): Agenda {
  return {
    ...agenda,
    evenements: agenda.evenements.map((e) => poserHoraires(e, h)),
    a_venir: {
      cette_semaine: agenda.a_venir.cette_semaine.map((e) => poserHoraires(e, h)),
      semaine_prochaine: agenda.a_venir.semaine_prochaine.map((e) => poserHoraires(e, h)),
      plus_tard: agenda.a_venir.plus_tard.map((e) => poserHoraires(e, h)),
    },
  };
}

export type ProjetFiltre = { id: number; name: string; hub_id: number; pole: string; archived: boolean; favori: boolean };
export type FiltresChoix = { personnes: { id: number; name: string }[]; projets: ProjetFiltre[] };

export function useAgenda(debut: string, fin: string, f: FiltresAgenda, annee = false) {
  // L'ordre des trois premiers paramètres ne bouge pas ; les filtres s'ajoutent à la suite.
  const requete = new URLSearchParams({ start: debut, end: fin, scope: f.scope });
  // The year view: the whole civil year, events only, without recurring occurrences (the API imposes `show`).
  if (annee) requete.set("period", "annee");
  else if (f.show) requete.set("show", f.show);
  if (f.personne) requete.set("person_id", f.personne);
  if (f.q) requete.set("q", f.q);
  for (const id of f.projets) requete.append("project_ids[]", String(id));
  if (f.favoris) requete.set("starred", "1");
  const adresse = requete.toString().replace(/%5B%5D/g, "[]");
  return useQuery<Agenda>({
    queryKey: ["agenda", adresse],
    queryFn: ({ signal }) => api<{ agenda: Agenda }>(`/agenda?${adresse}`, { signal }).then((r) => r.agenda),
    select: withInvitations,
    // En changeant de semaine, l'ancienne reste affichée le temps que la suivante arrive.
    placeholderData: (precedent: Agenda | undefined) => precedent,
  });
}

// Les personnes de mes hubs et les projets que je lis : de quoi choisir un filtre.
export function useFiltresAgenda() {
  return useQuery<FiltresChoix>({
    queryKey: ["agenda", "filtres"],
    queryFn: ({ signal }) => api<{ filtres: FiltresChoix }>("/agenda/filters", { signal }).then((r) => r.filtres),
    staleTime: 5 * 60_000,
  });
}
