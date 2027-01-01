import { useEffect } from "react";
import { useMutation, useQuery, useQueryClient, type QueryClient } from "@tanstack/react-query";
import { consumer } from "../lib/cable";
import type { CommentMenuData } from "../components/CommentCard";
import type { SubscriptionData } from "../components/SubscriptionBlock";
import { api } from "./client";

// Meetings. The page of one meeting (GET /my/meetings/:id, v1
// `schedule_entries#show`), and the recurring meeting types with their editions
// and decisions register (GET /meeting_types, GET /meeting_types/:id, v1
// `meeting_types#show`), and the gestures of the meeting page.

export type MeetingLink = { id: number; label: string; url: string; internal: boolean };

export type RecapSummary = { text: string; paragraphs: string[]; by_hand: boolean; edited_by: string | null; written_at: string | null };

export type MeetingTypeSummary = { id: number; name: string; description: string | null; links: MeetingLink[] };

export type MeetingEditing = {
  recording_id: number;
  title: string;
  starts_at: string | null;
  meeting_started_at: string | null;
  meeting_ended_at: string | null;
  actions_total: number;
  actions_settled: number;
  completion_percent: number;
  // The minutes' summary (~150 words); null when there is none (nothing shown).
  recap_summary?: string | null;
};

export type MeetingTypeDetail = MeetingTypeSummary & {
  total_actions: number;
  settled_actions: number;
  editions: MeetingEditing[];
  // `superseded`: another decision has replaced it since.
  decisions: { recording_id: number; edition_title: string; starts_at: string | null; decision: string; id?: number | null; superseded?: boolean }[];
};

export type Neighbour = { id: number; title: string; date_label: string | null; url: string };

export type AgendaPoint = {
  id: number;
  kind: "point" | "pause";
  title: string;
  duration_minutes: number | null;
  owner: string | null;
  owner_id: number | null;
  state: "current" | "covered" | "pause" | "pending";
  description_html: string | null;
  note_html: string | null;
  // Depuis quand la réunion est sur ce point (l'horloge du point courant) ; null ailleurs.
  current_since?: string | null;
  // La note du point se réécrit pour quiconque écrit au projet, sauf sur une pause.
  can_note?: boolean;
  note_source?: string | null;
  // Un point non traité reporté à la prochaine réunion du type (comme proposition).
  postponed_to?: { date: string; url: string | null } | null;
  // Michael, 2026-12-17 : les slides du point, partagées pendant la réunion.
  slides?: SlideDeck | null;
};

export type SlideDeck = {
  id: number;
  kind: "pdf" | "images";
  label: string;
  count: number;
  files: { name: string; url: string }[];
  uploaded_by: string | null;
  // La slide courante de TOUTE la réunion (de 0) : chacun avance, tout le monde suit.
  current_index: number;
  moved_by: string | null;
  moved_by_id: number | null;
  projector: string | null;
  projector_id: number | null;
  updated_at: string | null;
};

export type MeetingAction = {
  id: number;
  body: string;
  assignees: string[];
  assignee_ids: number[];
  added_by: string | null;
  state: "outstanding" | "todo_open" | "todo_done" | "done_inline" | "abandoned";
  carried: boolean;
  todo: { location: string | null; list_id: number | null; url: string | null; to_file?: boolean } | null;
  // Le détail de la tâche née : sa description et ses sous-tâches (null sans tâche).
  detail?: { description_html: string; subtasks: { id: number; title: string; completed: boolean }[] } | null;
  no_access: string | null;
};

export type MeetingDecision = { id: number; subject: string; outcome: string | null; created_by: string | null; created_at: string | null };

export type Person = { id: number; name: string };

export type TaskTargets = {
  projects: Person[];
  // The Academy activities to come or under way: each has one list of tasks (`id` is its project's).
  activities?: { id: number; name: string; from: string | null }[];
  // The activity this meeting is a session of: its tasks join that list on their own.
  default_activity?: string | null;
  lists: { id: number; label: string }[];
  list_projects: Person[];
  // The lists of the collective's « Tâches » (outside any project), offered first by « Ranger ».
  collective_lists?: { id: number; title: string; open_count: number }[];
  // Where « + Nouvelle liste… » creates one; null for whoever cannot write there.
  collective_todoset_id?: number | null;
};

// « + Nouvelle liste… » of « Ranger »: a list born in the collective's « Tâches ».
export function useCreateCollectiveList() {
  return useMutation({
    mutationFn: ({ todosetId, title }: { todosetId: number; title: string }) =>
      api<{ recording: { id: number } }>(`/todosets/${todosetId}/todolists`, { method: "POST", body: { title, description: "" } }).then((r) => r.recording.id),
  });
}

export type LastTimeTally = {
  owner_id: number | null;
  owner: string | null;
  total: number;
  settled: number;
  outstanding: number;
  percent: number;
  count_label: string;
  open_label: string | null;
  actions: { id: number; body: string; settled: boolean; state_label: string }[];
};

// A task still open from any earlier edition; `since`: where it was first noted.
// `kept`: it already is among this meeting's tasks.
export type OpenTask = {
  id: number;
  body: string;
  kept: boolean;
  owner_id: number | null;
  assignees: string[];
  since: { url: string; label: string };
  age_label: string | null;
};

export type LastTime = {
  previous: { id: number; label: string; url: string };
  summary_paragraphs: string[];
  minutes: boolean;
  total: number;
  tallies_title: string | null;
  tallies: LastTimeTally[];
  open_tasks: OpenTask[];
  can_carry: boolean;
};

export type TranscriptState =
  | { present: false }
  | {
      present: true;
      status: string;
      status_label: string;
      ready: boolean;
      audio_name: string | null;
      duration_label: string | null;
      voices_total: number;
      voices_attributed: number;
      processing_since: string | null;
      unavailable: boolean;
      failure: string | null;
      voices_url: string;
      download_url: string | null;
      // Relancer la transcription : après un échec, s'il y a un enregistrement.
      can_retry?: boolean;
      // Le détail technique d'un échec, aux administrateurs du hub seulement.
      error_detail?: string | null;
      // Une transcription est en file ou en cours : on ne redépose pas.
      busy?: boolean;
    };

export type TranscriptLine = { speaker: string; speaker_name: string; text: string; start?: number | null };

export type MeetingNote = { id: number; author: string; mine: boolean; html: string; updated_label: string };

// La fiche d'un événement (v1 `_details` et `_menu`) : le .ics, la synchro
// Google, la page de l'événement, et les inscriptions publiques (null à qui ne
// fait que lire le projet).
export type MeetingEvent = {
  ics_url: string;
  google_sync: { state: string; label: string; url: string | null } | null;
  page: { id: number; title: string; url: string; excerpt: string | null } | null;
  can_create_page: boolean;
  // form:true only when EventRegistrationForm#enabled (public_registrations); open
  // is whether the public form currently accepts sign-ups (not cancelled / not past).
  registrations: { form: false; can_open: boolean } | { form: true; open: boolean; status_label: string; count: number; url: string } | null;
  // La logistique d'une activité Academy (v1 `_details`), null ailleurs.
  logistics: {
    meeting_point: string | null;
    day_program_html?: string | null;
    accommodation_html: string | null;
    meals_html: string | null;
    packing_list: string[];
    facilitators: string[];
  } | null;
  can_cancel: boolean;
  can_reinstate: boolean;
  can_resync_google: boolean;
  // « Activer / Désactiver le mode réunion » : aux organisateurs, jamais pendant la réunion.
  // `meeting_data` : il y a de l'ordre du jour, un transcript ou un compte rendu à masquer.
  can_toggle_meeting_mode?: boolean;
  meeting_data?: boolean;
  // « Supprimer » in ··· Organisation: organizers and creator; `in_series` picks scope.
  can_delete?: boolean;
  in_series?: boolean;
  // Le reste du ··· de la fiche : déplacer (une destination existe), archiver et
  // désarchiver, et qui a été prévenu. Il n'y a pas de « Copier » : la v1 n'en offre pas pour un événement.
  can_move?: boolean;
  archived?: boolean;
  can_archive?: boolean;
  notified?: string[];
};

// La modale « Pointer les heures » : ses défauts, comme la v1 les prégarnit.
export type GroupTimesheetPerson = {
  id: number;
  name: string;
  logged: boolean;
  checked: boolean;
  kilometers: number;
  billable: boolean;
  beyond_package: boolean;
};
export type GroupTimesheet = {
  // « group » : le lot de tout le monde (organisateurs, admins du hub) ;
  // « self » : un participant, sa ligne seule.
  scope: "group" | "self";
  project_name: string;
  tracking_enabled: boolean;
  can_open_settings: boolean;
  day_label: string;
  correction: boolean;
  hours: number | null;
  note: string;
  note_max: number;
  people: GroupTimesheetPerson[];
};

// « Heures pointées » (v1 `timesheets/_section` et `_participants_stream`) : les
// lignes RATTACHÉES à l'événement (un fait) et les PRÉSUMÉES (même projet, même
// jour, rattachées à rien : une hypothèse), jamais mélangées.
export type EventTimesheetLine = {
  id: number;
  user_id: number;
  who: string;
  date_label: string;
  worked_on: string;
  on_event_day: boolean;
  note: string | null;
  hours: number;
  hours_label: string;
  nature: "billable" | "beyond_package" | "volunteer";
  nature_label: string;
  kilometers: number;
  kilometers_label: string | null;
  mine: boolean;
};
export type EventTimesheetPerson = { user_id: number; name: string; invited: boolean; organizer: boolean; attended: boolean; timesheets: EventTimesheetLine[] };
export type EventTimesheets = {
  // La section se rend (sinon seule la ligne de chaque participant porte des heures).
  section: boolean;
  // Réunion terminée : les lignes rattachées vivent sur la ligne de chaque personne.
  linked_in_participants: boolean;
  linked: EventTimesheetLine[];
  presumed: EventTimesheetLine[];
  count: number;
  hours_label: string;
  total_label: string | null;
  presumed_hint: string | null;
  delete_hint: string;
  people: EventTimesheetPerson[];
};

export type MeetingPage = {
  id: number;
  title: string;
  url_v1: string;
  project: { id: number; name: string; url: string } | null;
  when_label: string | null;
  // Event start (ISO 8601). Used to hide the legacy « Page » fact from 2026-11-01.
  starts_at?: string | null;
  location: string | null;
  // #381 : le lieu de formation du projet, seulement s'il a des coordonnées (jamais géocodé) ; null sinon.
  training_location: { name: string; address: string | null; latitude: number; longitude: number } | null;
  video_url: string | null;
  // « Obtenir un lien Google Meet » : offert tant que l'événement n'a pas de
  // lien (ni annulé, ni terminé) ; `available` dit si Google est branché.
  meeting_link_offer: { available: boolean } | null;
  // « N en ligne » : vrai pendant le créneau d'une réunion Google Meet ; le
  // nombre se lit à part (useMeetPresence), relu toutes les 30 secondes.
  meet_presence: boolean;
  notes_html: string | null;
  cancelled: { reason: string | null; by: string | null } | null;
  meeting_mode: boolean;
  can_organize: boolean;
  can_write: boolean;
  // « Cette réunion a eu lieu » (v1 `meeting_held`) : offert aux organisateurs sur
  // une réunion passée que personne n'a démarrée ; les horaires prévus
  // (`AAAA-MM-JJThh:mm`, heure locale) préremplissent le début et la fin réels.
  can_record_past_meeting?: boolean;
  // « Cette réunion n'a pas eu lieu » : remettre à venir une réunion démarrée ou terminée par erreur (organisateurs).
  can_reset_meeting?: boolean;
  // « Reprendre la réunion » : une réunion terminée trop tôt revient en cours (organisateurs et admins du hub).
  can_resume_meeting?: boolean;
  held_defaults?: { started_at: string | null; ended_at: string | null } | null;
  next_edition?: {
    hub_id: number;
    project_id: number;
    hint: string;
    // The next edition already exists: named, not planned twice.
    known: { date_label: string; url: string } | null;
  } | null;
  owner_options: Person[];
  people: Person[];
  status: "upcoming" | "running" | "ended" | null;
  // L'horloge de la réunion en cours : son démarrage et la durée prévue (seuils orange et rouge).
  started_at?: string | null;
  planned_minutes?: number | null;
  group_timesheet?: GroupTimesheet | null;
  timesheets?: EventTimesheets | null;
  type: { id: number; name: string; url: string } | null;
  previous: Neighbour | null;
  next: Neighbour | null;
  organizers: string[];
  participants: string[];
  // Who takes part (ids): « Qui » of a new task shows them first, the others behind a link.
  participant_ids?: number[];
  attendees: string[];
  agenda: AgendaPoint[];
  meeting_notes: MeetingNote[];
  my_note: { id: number; html: string; updated_label: string } | null;
  actions: MeetingAction[];
  // Les décisions consignées en séance (de l'événement, pas d'un point).
  decisions?: MeetingDecision[];
  task_targets: TaskTargets | null;
  minutes: {
    html: string;
    by_nova: boolean;
    retouched: boolean;
    template: string | null;
    edited_by: string | null;
    edited_at: string | null;
    nova_stamp: string | null;
    edit_stamp: string | null;
    // Sur un événement ordinaire seulement : le lien public du compte rendu, à qui écrit au projet.
    public_link?: { link: { active: boolean; path: string } | null } | null;
  } | null;
  // « Regénérer le résumé » that the next edition's « La dernière fois » tells.
  can_regenerate_summary?: boolean;
  // The minutes' summary (~150 words), shown in the Agenda panel and at the top of the page. Written by the daily
  // routine or by Nova; `by_hand` once a person corrected it (the routine then leaves it alone).
  recap_summary?: RecapSummary | null;
  can_edit_summary?: boolean;
  minutes_gestures: {
    source: string;
    by_hand: boolean;
    can_request: boolean;
    can_share: boolean;
    // Le lien public du compte rendu : null quand il n'y a rien à montrer ;
    // `link` null tant que personne n'en a obtenu un.
    public_link: { link: { active: boolean; path: string } | null } | null;
  } | null;
  creator: string | null;
  // Creation instant of the event (ISO 8601); footer byline « Ajouté par … · date ».
  created_at: string | null;
  recurrence_label: string | null;
  ended_times: string | null;
  type_links: MeetingLink[];
  last_time: LastTime | null;
  transcript: TranscriptState | null;
  comments: MeetingComment[];
  can_comment: boolean;
  thread_separators: { label: string; at: string }[];
  boosts: { id: number; content: string; author: string | null; mine: boolean }[];
  can_boost: boolean;
  proposals: MeetingProposals | null;
  event: MeetingEvent;
  subscription: SubscriptionData;
};

export type MeetingProposals = {
  items: {
    id: number;
    title: string;
    description: string | null;
    author: string | null;
    mine: boolean;
    postponed_from: string | null;
    refused: boolean;
    refused_by: string | null;
    refusal_note: string | null;
    supporters: string[];
    supported: boolean;
    can_support: boolean;
  }[];
  can_propose: boolean;
  closed_notice: string | null;
  can_decide: boolean;
  can_accept: boolean;
  postpone_to: string | null;
  postpone_unavailable: string | null;
  title_max: number;
  description_max: number;
  refusal_note_max: number;
};

export type MeetingComment = CommentMenuData & { author: string | null; created_at: string; created_label: string; voice_note: boolean };
// What a page hands to the thread under it: the meeting, or a retrospective.
export type ThreadData = {
  id: number;
  comments: MeetingComment[];
  can_comment: boolean;
  thread_separators?: { label: string; at: string }[];
  boosts: { id: number; content: string; author: string | null; mine: boolean }[];
  can_boost: boolean;
  subscription: SubscriptionData;
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);

// `hubId` : l'Agenda montre tous mes hubs, son panneau lit la page dans le hub de l'événement.
export function useMeeting(id: string | undefined, hubId?: number) {
  return useQuery({
    queryKey: ["meetings", "page", id, hubId ?? "courant"],
    queryFn: ({ signal }) => api<{ meeting: MeetingPage }>(`/my/meetings/${encodeURIComponent(id ?? "")}`, { signal, hubId }).then((r) => r.meeting),
    enabled: valid(id),
    retry: false,
  });
}

// Le direct de la page (`MeetingChannel`) : quand l'organisateur démarre la
// réunion, passe à un point, le termine, termine la réunion, qu'une tâche, une
// décision ou une proposition bouge, ou qu'une personne arrive, le serveur
// envoie un signal et la page relit la réunion, chez tous ceux qui l'ont
// ouverte. Après une coupure, on relit aussi : un signal a pu se perdre
// pendant ce temps. Et tant que la websocket est tombée (réseau de la salle,
// proxy), la page relit d'elle-même toutes les 15 s plutôt que de se figer.
export const STATEMENT_WITHOUT_DIRECT_MS = 15_000;
export function useMeetingLive(id: number | undefined) {
  const client = useQueryClient();
  useEffect(() => {
    if (!id) return;
    const reread = () => void client.invalidateQueries({ queryKey: ["meetings", "page", String(id)] });
    let statement: ReturnType<typeof setInterval> | undefined;
    const recordWithoutDirect = () => {
      if (statement === undefined) statement = setInterval(reread, STATEMENT_WITHOUT_DIRECT_MS);
    };
    const stopStatement = () => {
      clearInterval(statement);
      statement = undefined;
    };
    const c = consumer();
    if (!c) {
      recordWithoutDirect();
      return stopStatement;
    }
    let cut = false;
    const subscription = c.subscribe(
      { channel: "MeetingChannel", recording_id: id },
      {
        // Une slide qui avance porte sa position : on la pose sans tout relire.
        received: (data) => {
          const d = data as { type?: string; agenda_item_id?: number; index?: number; moved_by?: string | null; moved_by_id?: number | null } | null;
          if (d?.type === "slide" && typeof d.agenda_item_id === "number" && typeof d.index === "number") {
            setSlide(client, id, d.agenda_item_id, d.index, d.moved_by ?? null, d.moved_by_id ?? null);
          } else reread();
        },
        connecte: () => {
          stopStatement();
          if (cut) reread();
          cut = false;
        },
        disconnected: () => {
          cut = true;
          recordWithoutDirect();
        },
      },
    );
    return () => {
      stopStatement();
      subscription.close();
    };
  }, [client, id]);
}

// La présence (`MeetingPresenceChannel`, v1 `meeting_presence_controller`) :
// tant que la page d'une réunion est ouverte, elle bat toutes les 15 s. C'est
// ce battement qui fait d'une personne un « présent réel » quand la réunion
// tourne : ses visages s'allument chez tous, le compte rendu la nomme, les
// heures la proposent. Le serveur compte aussi l'abonnement comme un battement.
export const BEAT_MS = 15_000;
export function useMeetingPresenceBeat(id: number | undefined, active: boolean) {
  useEffect(() => {
    const c = consumer();
    if (!c || !id || !active) return;
    let beat: ReturnType<typeof setInterval> | undefined;
    const subscription = c.subscribe(
      { channel: "MeetingPresenceChannel", recording_id: id },
      {
        received: () => {},
        connecte: () => {
          clearInterval(beat);
          beat = setInterval(() => subscription.say?.("beat"), BEAT_MS);
        },
        disconnected: () => clearInterval(beat),
      },
    );
    return () => {
      clearInterval(beat);
      subscription.close();
    };
  }, [id, active]);
}

// « N en ligne » (v1 `meet_presences#count`) : null quand on ne sait pas.
export const PRESENCE_MS = 30_000;
export function useMeetPresence(id: number, enabled: boolean) {
  return useQuery({
    queryKey: ["meetings", "presence", id],
    queryFn: ({ signal }) => api<{ meet_presence: { count: number | null } }>(`/my/meetings/${id}/meet_presence`, { signal }).then((r) => r.meet_presence.count),
    enabled,
    refetchInterval: PRESENCE_MS,
    retry: false,
  });
}

export function useMeetingTypes() {
  return useQuery({
    queryKey: ["meetings", "types"],
    queryFn: ({ signal }) => api<{ meeting_types: MeetingTypeSummary[] }>("/meeting_types", { signal }).then((r) => r.meeting_types),
    retry: false,
  });
}

export function useMeetingType(id: string | undefined) {
  return useQuery({
    queryKey: ["meetings", "type", id],
    queryFn: ({ signal }) => api<{ meeting_type: MeetingTypeDetail }>(`/meeting_types/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.meeting_type),
    enabled: valid(id),
    retry: false,
  });
}

// The gestures go through the existing doors, nested under the event's
// recording: meeting_start / meeting_end, agenda_items (create, update,
// destroy, reorder, cover), meeting_notes (my note) and meeting_actions (add,
// edit, settle, file, remove). Each one rereads the page when it settles.
function useGesture<V, R = unknown>(meetingId: number, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => client.invalidateQueries({ queryKey: ["meetings", "page", String(meetingId)] }),
  });
}

export type PointFields = { kind: "point" | "pause"; title: string; owner_id: number | null; duration_minutes: number | null; description?: string };

export const useStartMeeting = (id: number) => useGesture(id, () => api(`/recordings/${id}/meeting_start`, { method: "POST" }));
// Le lien de visio est un GESTE, jamais automatique (v1 ISC-821) : Google crée
// la salle et son adresse rejoint le champ Lieu.
export const useCreateMeetingLink = (id: number) => useGesture(id, () => api(`/recordings/${id}/meeting_link`, { method: "POST" }));
// Lieu seul, depuis la fiche (le composer n'a plus ce champ) : PATCH partiel
// sur /recordings/:id/schedule_entry, les horaires absents sont complétés côté API.
export const useUpdateMeetingLocation = (id: number) =>
  useGesture(id, (location: string) =>
    api(`/recordings/${id}/schedule_entry`, {
      method: "PATCH",
      body: { recurring_scope: "this", schedule_entry: { location } },
    }),
  );
// Le lien public du compte rendu : l'obtenir, puis le désactiver ou le réactiver.
// Correct the summary by hand (an empty string clears it, and the daily routine writes a new one).
export const useWriteSummary = (id: number) => useGesture(id, (summary: string) => api(`/recordings/${id}/recap_summary`, { method: "PATCH", body: { summary } }));
export const useRegenerateSummary = (id: number) => useGesture(id, () => api(`/recordings/${id}/recap_summary`, { method: "POST" }));
export const useCreateMinutesLink = (id: number) => useGesture(id, () => api(`/recordings/${id}/public_link`, { method: "POST" }));
export const useToggleMinutesLink = (id: number) => useGesture(id, (active: boolean) => api(`/recordings/${id}/public_link`, { method: "PATCH", body: { active } }));
// « Désactiver / Activer le mode réunion » : the desired value, never a toggle.
export const useMeetingMode = (id: number) =>
  useGesture(id, (enabled: boolean) => api(`/recordings/${id}`, { method: "PATCH", body: { meeting_mode: enabled } }));
export type GroupTimesheetSend = {
  hours: number;
  description: string;
  people: { user_id: number; kilometers: number; billable: boolean; beyond_package: boolean }[];
};
// Pointer les heures du groupe : un lot neuf (POST), ou la correction du lot (PATCH).
export const useGroupTimesheet = (id: number) =>
  useGesture(id, ({ correction, ...body }: GroupTimesheetSend & { correction: boolean }) =>
    api<{ recordings?: unknown[]; updated?: number; created?: number; trashed?: number }>(`/recordings/${id}/timesheets`, { method: correction ? "PATCH" : "POST", body }),
  );
// Les projets où l'événement peut aller (la liste entière, filtrée à l'écran).
export function useMoveTargets(id: number, enabled: boolean) {
  return useQuery({
    queryKey: ["meetings", "move-targets", id],
    queryFn: ({ signal }) => api<{ projects: { id: number; name: string }[] }>(`/my/meetings/${id}/move_targets`, { signal }).then((r) => r.projects),
    enabled,
    retry: false,
  });
}
function useFiling<V>(meetingId: number, call: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () =>
      Promise.all([
        client.invalidateQueries({ queryKey: ["meetings", "page", String(meetingId)] }),
        client.invalidateQueries({ queryKey: ["agenda"] }),
        client.invalidateQueries({ queryKey: ["meetings"], predicate: (q) => q.queryKey[1] !== "page" }),
      ]),
  });
}
export const useMoveMeeting = (id: number) => useFiling(id, (projectId: number) => api(`/my/meetings/${id}/move`, { method: "PATCH", body: { target_project_id: projectId } }));
// Archiver et désarchiver (la restauration est exacte : les enfants reviennent avec lui).
export const useArchiveMeeting = (id: number) => useFiling(id, (archive: boolean) => api(`/recordings/${id}/${archive ? "archive" : "restore"}`, { method: "POST" }));
// Supprimer la réunion (à la corbeille), selon la portée sur une série.
export const useDeleteMeeting = (id: number) => {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (d: { scope: "this" | "following" | "all"; hubId?: number }) =>
      api<void>(`/recordings/${id}/schedule_entry?recurring_scope=${d.scope}`, { method: "DELETE", hubId: d.hubId }),
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: ["agenda"] }), client.invalidateQueries({ queryKey: ["meetings"] })]),
  });
};
export const useRecordHeld = (id: number) =>
  useGesture(id, (b: { meeting_started_at: string; meeting_ended_at: string }) => api(`/recordings/${id}/meeting_held`, { method: "POST", body: b }));
export const useResetMeeting = (id: number) => useGesture(id, () => api(`/recordings/${id}/meeting_reset`, { method: "POST" }));
export const useMeetingSummary = (id: number) => useGesture(id, () => api(`/recordings/${id}/meeting_resume`, { method: "POST" }));
export const useEndMeeting = (id: number) => useGesture(id, () => api(`/recordings/${id}/meeting_end`, { method: "POST" }));
export const useAddPoint = (id: number) =>
  useGesture(id, (f: PointFields) => api<{ agenda_item: { id: number } }>(`/recordings/${id}/agenda_items`, { method: "POST", body: f }));
export const useEditPoint = (id: number) =>
  useGesture(id, ({ pointId, ...f }: Partial<PointFields> & { pointId: number }) => api(`/recordings/${id}/agenda_items/${pointId}`, { method: "PATCH", body: f }));
// Michael, 2026-12-16: un point non traité part à la prochaine réunion du même type, comme proposition.
export const usePostponePoint = (id: number) =>
  useGesture(id, (pointId: number) =>
    api<{ postponed_to: { recording_id: number | null; title: string | null; starts_at: string | null } }>(`/recordings/${id}/agenda_items/${pointId}/postpone`, { method: "POST" }),
  );
export const useRemovePoint = (id: number) => useGesture(id, (pointId: number) => api(`/recordings/${id}/agenda_items/${pointId}`, { method: "DELETE" }));
export const useReorderPoints = (id: number) =>
  useGesture(id, (ids: number[]) =>
    api(`/recordings/${id}/agenda_items/reorder`, { method: "PATCH", body: { order: ids.map((pointId, position) => ({ id: pointId, position })) } }),
  );
export const useCoverPoint = (id: number) =>
  useGesture(id, ({ pointId, covered }: { pointId: number; covered: boolean }) =>
    api(`/recordings/${id}/agenda_items/${pointId}/cover`, { method: covered ? "PATCH" : "DELETE" }),
  );

// My note: POST creates it or rewrites it (the API only ever writes the bearer's own).
export const useSaveMyNote = (id: number) => useGesture(id, (body: string) => api(`/recordings/${id}/meeting_notes`, { method: "POST", body: { body } }));

export type ActionFields = { body: string; assignee_ids: number[]; project_id?: number | null; todolist_recording_id?: number | null };

const actions = (id: number) => `/recordings/${id}/meeting_actions`;
export const useAddAction = (id: number) => useGesture(id, (f: ActionFields) => api(actions(id), { method: "POST", body: f }));
export const useEditAction = (id: number) =>
  useGesture(id, ({ actionId, ...f }: ActionFields & { actionId: number }) => api(`${actions(id)}/${actionId}`, { method: "PATCH", body: f }));
export const useRemoveAction = (id: number) => useGesture(id, (actionId: number) => api(`${actions(id)}/${actionId}`, { method: "DELETE" }));
// Les décisions de la réunion (Michael, 2026-12-17).
// ── Les slides d'un point (Michael, 2026-12-17) ─────────────────────────────
// La slide courante se pose tout de suite dans la page (et chez les autres par
// le direct), le serveur la retient pour la réunion entière.
export function setSlide(client: QueryClient, meetingId: number, itemId: number, index: number, movedBy: string | null, movedById: number | null) {
  client.setQueriesData<MeetingPage>({ queryKey: ["meetings", "page", String(meetingId)] }, (m) =>
    m
      ? {
          ...m,
          agenda: m.agenda.map((p) => (p.id === itemId && p.slides ? { ...p, slides: { ...p.slides, current_index: Math.max(0, Math.min(p.slides.count - 1, index)), moved_by: movedBy, moved_by_id: movedById } } : p)),
        }
      : m,
  );
}
const slides = (id: number, itemId: number) => `/recordings/${id}/agenda_items/${itemId}/slides`;
export const useAttachSlides = (id: number) =>
  useGesture(id, ({ itemId, signedIds, pageCount }: { itemId: number; signedIds: string[]; pageCount: number }) =>
    api<{ slides: SlideDeck }>(slides(id, itemId), { method: "PUT", body: { signed_ids: signedIds, page_count: pageCount } }),
  );
export const useRemoveSlides = (id: number) => useGesture(id, (itemId: number) => api(slides(id, itemId), { method: "DELETE" }));
export function useMoveSlide(id: number, me: { name: string; id: number } | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ itemId, index }: { itemId: number; index: number }) => api(`${slides(id, itemId)}/position`, { method: "PATCH", body: { index } }),
    onMutate: ({ itemId, index }) => setSlide(client, id, itemId, index, me?.name ?? null, me?.id ?? null),
    onError: () => client.invalidateQueries({ queryKey: ["meetings", "page", String(id)] }),
  });
}
export const useProjectSlides = (id: number) =>
  useGesture(id, ({ itemId, on }: { itemId: number; on: boolean }) => api(`${slides(id, itemId)}/projection`, { method: on ? "PUT" : "DELETE", keepalive: !on }));

export type DecisionFields = { subject: string; outcome: string | null };
const decisions = (id: number) => `/recordings/${id}/meeting_decisions`;
export const useAddDecision = (id: number) => useGesture(id, (f: DecisionFields) => api(decisions(id), { method: "POST", body: f }));
export const useEditDecision = (id: number) =>
  useGesture(id, ({ decisionId, ...f }: DecisionFields & { decisionId: number }) => api(`${decisions(id)}/${decisionId}`, { method: "PATCH", body: f }));
export const useRemoveDecision = (id: number) => useGesture(id, (decisionId: number) => api(`${decisions(id)}/${decisionId}`, { method: "DELETE" }));

export const useSettleAction = (id: number) =>
  useGesture(id, ({ actionId, settled }: { actionId: number; settled: boolean }) =>
    api(`${actions(id)}/${actionId}/done_inline`, { method: settled ? "POST" : "DELETE" }),
  );

// Filing the task born with the action (v1 « Ranger la tâche »): into an
// existing list, into a new list of a project, or, when no task was born (a
// meeting project without to-dos), by promoting it with its assignee and date.
// `project_id` alone files the task among the loose ones of a project: for an Academy activity, its one list.
type Place = { todolist_recording_id: number } | { project_id: number };
export type FileTask =
  | ({ kind: "move"; actionId: number } & Place)
  | ({ kind: "promote"; actionId: number } & Place & { assignee_id: number | null; due_on: string | null })
  | { kind: "new_list"; actionId: number; project_id: number; name: string; assignee_id?: number | null; due_on?: string | null };

export const useFileTask = (id: number) =>
  useGesture(id, (f: FileTask) => {
    const { kind, actionId, ...body } = f;
    const path = `${actions(id)}/${actionId}`;
    if (kind === "move") return api(`${path}/todo`, { method: "PATCH", body });
    if (kind === "promote") return api(`${path}/promote`, { method: "POST", body });
    return api(`${path}/new_todolist`, { method: "POST", body });
  });

// The minutes: written by hand (PATCH, an empty string empties them), asked of
// Nova (POST, a job; `force` acknowledges replacing minutes written by hand),
// and shared again with the participants.
export const useWriteMinutes = (id: number) => useGesture(id, (minutes: string) => api(`/recordings/${id}/minutes`, { method: "PATCH", body: { minutes } }));
export const useAskNova = (id: number) => useGesture(id, (force: boolean) => api(`/recordings/${id}/minutes`, { method: "POST", body: force ? { force: true } : {} }));
export const useShareMinutes = (id: number) => useGesture(id, () => api(`/recordings/${id}/minutes/share`, { method: "POST" }));

// Sorting the tasks still open from the earlier editions: kept (and handed to
// someone else on the way), all kept at once, done or dropped, and undone.
export const useCarry = (id: number) =>
  useGesture(id, ({ actionId, assigneeId: assignedId }: { actionId: number; assigneeId?: number }) =>
    api(`/recordings/${id}/last_time/carry/${actionId}`, { method: "POST", body: assignedId ? { assignee_id: assignedId } : undefined }),
  );
export const useSortTask = (id: number) =>
  useGesture(id, ({ actionId, gesture, undo }: { actionId: number; gesture: "settle" | "abandon"; undo?: boolean }) =>
    api(`/recordings/${id}/last_time/${gesture}/${actionId}`, { method: undo ? "DELETE" : "POST" }),
  );
export const useCarryAll = (id: number) =>
  useGesture(id, () => api<{ meeting_actions: unknown[] }>(`/recordings/${id}/last_time/carry_all`, { method: "POST" }));

// The transcript, read only: its lines are fetched when someone opens it.
export function useTranscript(id: number, enabled: boolean) {
  return useQuery({
    queryKey: ["meetings", "transcript", id],
    queryFn: ({ signal }) =>
      api<{ transcript: { lines: TranscriptLine[]; voices_total: number } }>(`/recordings/${id}/transcript`, { signal }).then((r) => r.transcript),
    enabled,
    retry: false,
  });
}

// What the voices screen reads in one call (GET /recordings/:id/transcript/attribution):
// the speakers and lines, who can receive a voice (hub humans carrying the event,
// those who attended first), the outside people already met, and several telling
// excerpts per voice. The lists come from the model as they are.
export type VoiceSpeaker = {
  id: number;
  label: string;
  voice_label: string;
  user_id: number | null;
  contact_id: number | null;
  display_name: string;
  attributed: boolean;
  recognized: boolean;
};
export type VoiceLine = { speaker: string; speaker_name: string; text: string; start?: number | null };
export type VoicePerson = { value: string; label: string; attended?: boolean };
export type VoiceAttribution = {
  transcript: { id: number; audio_attached: boolean; voices_total: number; voices_attributed: number; speakers: VoiceSpeaker[]; lines: VoiceLine[] };
  people: VoicePerson[];
  contacts: VoicePerson[];
  excerpts: Record<string, { text: string; start: number | null; rank: number }[]>;
};

export function useVoiceAttribution(id: string | undefined) {
  return useQuery({
    queryKey: ["meetings", "attribution", id],
    queryFn: ({ signal }) => api<{ attribution: VoiceAttribution }>(`/recordings/${id}/transcript/attribution`, { signal }).then((r) => r.attribution),
    enabled: valid(id),
    retry: false,
  });
}

// One voice at a time, at every change: closing the tab midway costs nothing.
// `designation` is « user:12 », « contact:7 » or null to detach. The refusal
// comes back to the screen, which puts the previous choice back.
export function useAttributeVoice(id: string) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { speakerId: number; designation: string | null }) =>
      api<{ transcript: VoiceAttribution["transcript"] }>(`/recordings/${id}/transcript/voices`, { method: "PATCH", body: { voices: { [v.speakerId]: v.designation } } }),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["meetings", "attribution", id] });
      void client.invalidateQueries({ queryKey: ["meetings", "transcript", Number(id)] });
      void client.invalidateQueries({ queryKey: ["meetings", "page", id] });
    },
  });
}

// An outside person (no account) created and given the voice in one gesture.
export function useAddVoiceContact(id: string) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { speakerId: number; fullName: string; email: string }) =>
      api<{ contact: { id: number; display_name: string } }>(`/recordings/${id}/transcript/contact`, {
        method: "POST",
        body: { speaker_id: v.speakerId, full_name: v.fullName, ...(v.email.trim() ? { email: v.email.trim() } : {}) },
      }),
    onSettled: () => {
      void client.invalidateQueries({ queryKey: ["meetings", "attribution", id] });
      void client.invalidateQueries({ queryKey: ["meetings", "transcript", Number(id)] });
      void client.invalidateQueries({ queryKey: ["meetings", "page", id] });
    },
  });
}

// Depositing: the recording (multipart, the server transcribes it), or a
// transcript already made (the file's text or the pasted text, read by the
// server), and starting the server transcription again.
export const useDepositAudio = (id: number) =>
  useGesture(id, (file: File) => {
    const body = new FormData();
    body.append("audio", file);
    return api(`/recordings/${id}/transcript/audio`, { method: "POST", body: body });
  });
export const useDepositTranscript = (id: number) =>
  useGesture(id, (text: string) => api(`/recordings/${id}/transcript`, { method: "POST", body: { transcript: text } }));
export const useRetryTranscript = (id: number) => useGesture(id, () => api(`/recordings/${id}/transcript/retry`, { method: "POST" }));

// The thread under a recording (comments), on the doors every recording has.
// The page that holds it says which query to reread, and in which hub.
export type ThreadPlace = { queryKey: readonly unknown[]; hubId?: number };
const meetingPlace = (id: number): ThreadPlace => ({ queryKey: ["meetings", "page", String(id)] });
function useThreadGesture<V>(place: ThreadPlace, call: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({ mutationFn: call, onSettled: () => client.invalidateQueries({ queryKey: place.queryKey }) });
}
export const useCommentRecording = (id: number, place: ThreadPlace = meetingPlace(id)) =>
  useThreadGesture(place, (html: string) => api(`/recordings/${id}/comments`, { method: "POST", body: { body: html }, hubId: place.hubId }));

// Agenda proposals: propose, withdraw (author) or delete (organizers), add to the agenda, postpone.
const proposals = (id: number) => `/recordings/${id}/agenda_proposals`;
export const usePropose = (id: number) =>
  useGesture(id, (f: { title: string; description: string }) => api(proposals(id), { method: "POST", body: f }));
export const useRemoveProposal = (id: number) => useGesture(id, (pid: number) => api(`${proposals(id)}/${pid}`, { method: "DELETE" }));
export const useAcceptProposal = (id: number) => useGesture(id, (pid: number) => api(`${proposals(id)}/${pid}/accept`, { method: "POST" }));
export const usePostponeProposal = (id: number) =>
  useGesture(id, (pid: number) => api<{ postponed_to: { title: string | null } }>(`${proposals(id)}/${pid}/postpone`, { method: "POST" }));
// Refusing with a note (the proposal stays, the author is notified), then
// editing the note or deleting it (an empty note); supporting a point.
export const useRefuseProposal = (id: number) =>
  useGesture(id, (v: { pid: number; note: string }) => api(`${proposals(id)}/${v.pid}/refuse`, { method: "POST", body: { note: v.note } }));
export const useRefusalNote = (id: number) =>
  useGesture(id, (v: { pid: number; note: string }) => api(`${proposals(id)}/${v.pid}/refusal_note`, { method: "PATCH", body: { note: v.note } }));
export const useSupportProposal = (id: number) =>
  useGesture(id, (v: { pid: number; on: boolean }) => api(`${proposals(id)}/${v.pid}/support`, { method: v.on ? "POST" : "DELETE" }));

// La page de l'événement (v1 `pages#new`) : un document enfant, créé une fois.
export const useCreateEventPage = (id: number) =>
  useGesture(id, () => api<{ recording: { id: number } }>(`/recordings/${id}/page`, { method: "POST" }).then((r) => r.recording));

// « Ouvrir les inscriptions publiques » (v1 `_menu`) : la porte de #226.
export const useCancelEvent = (id: number) =>
  useGesture(id, (reason: string) => api(`/recordings/${id}/cancel`, { method: "POST", body: { reason } }));
export const useReinstateEvent = (id: number) => useGesture(id, () => api(`/recordings/${id}/cancel`, { method: "DELETE" }));
export const useResyncGoogle = (id: number) => useGesture(id, () => api(`/recordings/${id}/google_sync`, { method: "POST" }));
export const useOpenRegistrations = (id: number) =>
  useGesture(id, () => api(`/my/events/${id}/registration_form`, { method: "POST" }));

// Le point courant : « Passer à ce point » et « Terminer ce point » (organisateurs,
// réunion en cours ; la garde reste au modèle).
export const useMoveToPoint = (id: number) =>
  useGesture(id, (pointId: number) => api(`/recordings/${id}/current_agenda_item`, { method: "PATCH", body: { agenda_item_id: pointId } }));
export const useFinishPoint = (id: number) => useGesture(id, () => api(`/recordings/${id}/current_agenda_item/finish`, { method: "POST" }));
// La note partagée d'un point : une réécriture, la chaîne vide la vide.
export const useSavePointNote = (id: number) =>
  useGesture(id, ({ pointId, html, background }: { pointId: number; html: string; background?: boolean }) =>
    api(`/recordings/${id}/agenda_items/${pointId}/note`, {
      method: "PUT",
      body: { body_html: html, ...(background ? { background: true } : {}) },
    }),
  );

// Le détail d'une tâche née d'une action : description, sous-tâches.
export const useSaveTaskDescription = (id: number) =>
  useGesture(id, ({ actionId, html }: { actionId: number; html: string }) => api(`${actions(id)}/${actionId}/description`, { method: "PATCH", body: { description: html } }));
export const useAddSubtask = (id: number) =>
  useGesture(id, ({ actionId, title }: { actionId: number; title: string }) => api(`${actions(id)}/${actionId}/subtasks`, { method: "POST", body: { title } }));
export const useToggleSubtask = (id: number) =>
  useGesture(id, ({ actionId, subtaskId }: { actionId: number; subtaskId: number }) => api(`${actions(id)}/${actionId}/subtasks/${subtaskId}`, { method: "PATCH", body: {} }));

// Importer un .docx comme MA note : à la suite de ce qui est écrit, ou en remplaçant.
export type WordMode = "append" | "replace";
export const useImportWord = (id: number) =>
  useGesture(id, ({ file, mode }: { file: File; mode: WordMode }) => {
    const form = new FormData();
    form.append("file", file);
    form.append("mode", mode);
    return api<{ meeting_note: { body_html: string | null }; warnings?: string[] }>(`/recordings/${id}/meeting_notes/import`, { method: "POST", body: form });
  });
