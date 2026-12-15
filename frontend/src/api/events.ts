import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { agendaApresDeplacement, type Agenda, type HorairesEvenement } from "./agenda";
import { api } from "./client";

// The event composer (v1 `calendar#new_event` and `schedule_entries#edit`).
// It reads GET /my/events/new and GET /my/events/:id/edit, and writes through
// the doors the v1 screen shares with the API: POST /calendar/events, PATCH and
// DELETE /recordings/:id/schedule_entry (`ScheduleEntryComposition`, recurrence
// and scope included).

export type DateTime = { date: string; time: string };
// `academy`: the project is an Academy activity, where the logistics section belongs (v1 `show_logistics`).
export type ProjectOption = { value: string; label: string; pole?: string | null; academy?: boolean };
export type PoleOption = { value: string; label: string };
export type PersonOption = { id: number; name: string };
export type MeetingTypeOption = { id: number; name: string };

// The logistics of an Academy session (v1 « Logistique (facultatif) »): the meeting point, the lodging and
// the meals (rich text, sanitised HTML), what to bring (one entry per line) and the facilitators (hub contacts).
export type EventLogistics = {
  meeting_point: string;
  // The day's schedule, hour by hour (rich text); absent from older answers.
  day_program?: string;
  accommodation_info: string;
  meals_info: string;
  packing_list: string;
  facilitator_ids: number[];
};

type ComposerCommon = {
  people: PersonOption[];
  meeting_types: MeetingTypeOption[];
  meeting_types_admin: boolean;
};

export type EventComposerNew = ComposerCommon & {
  hub: { id: number; name: string };
  hubs: { id: number; name: string }[];
  no_project: boolean;
  targets: ProjectOption[];
  target: string;
  // Calendrier unique (2026-12-15): every event lives in the hub agenda; its pole is chosen (empty = Transversal).
  poles: PoleOption[];
  pole_id: string | null;
  starts: DateTime;
  ends: DateTime;
  recurrences: { value: string; label: string }[];
  // Defaults on open: the current user as organizer and participant (when proposable).
  organizer_ids: number[];
  participant_ids: number[];
  // The hub contacts a facilitator can be chosen among (the Academy directory).
  facilitators: PersonOption[];
  // « Planifier la prochaine » : le type et les personnes de l'édition terminée, la date reste à choisir.
  prefill?: { title: string; meeting_type_id: number; all_day?: boolean; organizer_ids: number[]; participant_ids: number[] } | null;
};

export type EventComposerEdit = ComposerCommon & {
  id: number;
  hub_id: number;
  title: string;
  starts: DateTime;
  ends: DateTime | null;
  all_day: boolean;
  in_series: boolean;
  // The series rule's own dates (null outside a series): what « et les
  // suivants » and « toute la série » write, with the person's change carried over.
  series_starts: DateTime | null;
  series_ends: DateTime | null;
  recurrence_label: string | null;
  meeting_mode: boolean;
  meeting_type_id: number | null;
  organizer_ids: number[];
  participant_ids: number[];
  // Public registrations: EventRegistrationForm#enabled (same flag as the meeting page).
  public_registrations: boolean;
  // Place alone (video URL stripped); `video_url` is put back on save so Meet stays.
  location: string;
  video_url: string | null;
  project_id: number;
  can_write: boolean;
  // Only an Academy seance still names its session here; an event never changes project.
  projects: ProjectOption[];
  pole_id: string | null;
  // Empty on an Academy seance: it keeps its session's pole.
  poles: PoleOption[];
  logistics: EventLogistics;
  facilitators: PersonOption[];
};

export type Scope = "this" | "following" | "all";

// The fields the composer sends, under `schedule_entry` (the v1 form's keys).
export type EventFields = {
  title: string;
  starts_at: string;
  ends_at: string;
  all_day: boolean;
  meeting_mode: boolean;
  meeting_type_id?: string;
  // The event's pole id, empty = Transversal (sent only when the composer offers the field).
  pole_id?: string;
  organizer_ids?: number[];
  participant_ids: number[];
  // Opens/closes the public registration form (creates it when checked).
  public_registrations: boolean;
  // Free-text place; may include the video URL when the form recombines it.
  location: string;
  recurrence?: string;
  recurrence_until?: string;
  interval?: string;
  monthday?: string;
  weekdays?: string[];
  // Academy logistics, sent only while the target is an Academy activity.
  meeting_point?: string;
  day_program?: string;
  accommodation_info?: string;
  meals_info?: string;
  packing_list?: string;
  facilitator_ids?: number[];
};

export const eventsKey = ["events"] as const;

export function useEventComposerNew(hubId: number | null, date: string | null, target: string | null, nextFrom: string | null = null) {
  const params = new URLSearchParams();
  if (date) params.set("date", date);
  if (target) params.set("target_project_id", target);
  if (nextFrom) params.set("next_from", nextFrom);
  return useQuery({
    queryKey: [...eventsKey, "new", hubId, date, target, nextFrom],
    queryFn: ({ signal }) => api<{ composer: EventComposerNew }>(`/my/events/new?${params}`, { signal, hubId }).then((r) => r.composer),
    retry: false,
  });
}

export function useEventComposerEdit(id: string | undefined) {
  return useQuery({
    queryKey: [...eventsKey, "edit", id],
    queryFn: ({ signal }) => api<{ event: EventComposerEdit }>(`/my/events/${encodeURIComponent(id ?? "")}/edit`, { signal }).then((r) => r.event),
    enabled: Boolean(id && /^\d+$/.test(id)),
    retry: false,
    // A composer works on a snapshot: refetching under the person's hands would reset nothing, but would waste a request.
    refetchOnWindowFocus: false,
  });
}

// Writes refresh the agenda and the meeting pages, which read the same events.
function useRefresh() {
  const client = useQueryClient();
  return () =>
    Promise.all([
      client.invalidateQueries({ queryKey: ["agenda"] }),
      client.invalidateQueries({ queryKey: ["meetings"] }),
      client.invalidateQueries({ queryKey: eventsKey }),
    ]);
}

export function useCreateEvent() {
  const refresh = useRefresh();
  return useMutation({
    mutationFn: (c: { hubId: number; target: string; fields: EventFields }) =>
      api<{ recording: { id: number } }>("/calendar/events", {
        method: "POST",
        hubId: c.hubId,
        body: { target_project_id: c.target, organizers_in_participants: "1", schedule_entry: c.fields },
      }),
    onSuccess: () => void refresh(),
  });
}

export function useUpdateEvent(id: number) {
  const refresh = useRefresh();
  return useMutation({
    mutationFn: (u: { hubId: number; scope: Scope; targetProjectId?: string; fields: EventFields }) =>
      api<{ recording: { id: number } }>(`/recordings/${id}/schedule_entry`, {
        method: "PATCH",
        hubId: u.hubId,
        body: {
          recurring_scope: u.scope,
          organizers_in_participants: "1",
          ...(u.targetProjectId ? { target_project_id: u.targetProjectId } : {}),
          schedule_entry: u.fields,
        },
      }),
    onSuccess: () => void refresh(),
  });
}

// Drag on the week grid: this occurrence only (a series occurrence detaches), duration kept.
// The cache moves at once and comes back if the write fails.
export function useDeplacerEvenement() {
  const client = useQueryClient();
  const refresh = useRefresh();
  return useMutation({
    mutationFn: (h: HorairesEvenement) =>
      api(`/recordings/${h.id}/schedule_entry`, {
        method: "PATCH",
        hubId: h.hubId,
        body: {
          recurring_scope: "this",
          schedule_entry: { starts_at: h.starts_at, ends_at: h.ends_at, all_day: h.all_day },
        },
      }),
    onMutate: async (h) => {
      await client.cancelQueries({ queryKey: ["agenda"] });
      const precedent = client.getQueriesData<Agenda>({ queryKey: ["agenda"] });
      client.setQueriesData<Agenda>({ queryKey: ["agenda"] }, (agenda) => (agenda ? agendaApresDeplacement(agenda, h) : agenda));
      return { precedent };
    },
    onError: (_err, _h, ctx) => {
      for (const [cle, donnees] of ctx?.precedent ?? []) client.setQueryData(cle, donnees);
    },
    onSettled: () => refresh(),
  });
}

export function useDeleteEvent(id: number) {
  const refresh = useRefresh();
  return useMutation({
    mutationFn: (d: { hubId: number; scope: Scope }) =>
      api<void>(`/recordings/${id}/schedule_entry?recurring_scope=${d.scope}`, { method: "DELETE", hubId: d.hubId }),
    onSuccess: () => void refresh(),
  });
}
