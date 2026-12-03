import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Meetings, read side. The page of one meeting (GET /my/meetings/:id, v1
// `schedule_entries#show`), and the recurring meeting types with their editions
// and decisions register (GET /meeting_types, GET /meeting_types/:id, v1
// `meeting_types#show`). The gestures still live on the v1 screen (`url_v1`).

export type MeetingLink = { id: number; label: string; url: string; internal: boolean };

export type MeetingTypeSummary = { id: number; name: string; description: string | null; links: MeetingLink[] };

export type MeetingEdition = {
  recording_id: number;
  title: string;
  starts_at: string | null;
  meeting_started_at: string | null;
  meeting_ended_at: string | null;
  actions_total: number;
  actions_settled: number;
  completion_percent: number;
};

export type MeetingTypeDetail = MeetingTypeSummary & {
  total_actions: number;
  settled_actions: number;
  editions: MeetingEdition[];
  decisions: { recording_id: number; edition_title: string; starts_at: string | null; decision: string }[];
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
};

export type MeetingAction = {
  id: number;
  body: string;
  assignees: string[];
  state: "outstanding" | "todo_open" | "todo_done" | "done_inline";
  carried: boolean;
  todo: { location: string | null; url: string | null } | null;
};

export type MeetingPage = {
  id: number;
  title: string;
  url_v1: string;
  project: { id: number; name: string; url: string } | null;
  when_label: string | null;
  location: string | null;
  video_url: string | null;
  notes_html: string | null;
  cancelled: { reason: string | null; by: string | null } | null;
  meeting_mode: boolean;
  can_organize: boolean;
  owner_options: { id: number; name: string }[];
  status: "upcoming" | "running" | "ended" | null;
  type: { id: number; name: string; url: string } | null;
  previous: Neighbour | null;
  next: Neighbour | null;
  organizers: string[];
  participants: string[];
  attendees: string[];
  agenda: AgendaPoint[];
  meeting_notes: { id: number; author: string; html: string; updated_label: string }[];
  actions: MeetingAction[];
  minutes: { html: string; by_nova: boolean; template: string | null; edited_by: string | null } | null;
};

const valid = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function useMeeting(id: string | undefined) {
  return useQuery({
    queryKey: ["meetings", "page", id],
    queryFn: ({ signal }) => api<{ meeting: MeetingPage }>(`/my/meetings/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.meeting),
    enabled: valid(id),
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
// destroy, reorder, cover). Each one rereads the page when it settles.
function useGesture<V, R = unknown>(meetingId: number, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => client.invalidateQueries({ queryKey: ["meetings", "page", String(meetingId)] }),
  });
}

export type PointFields = { kind: "point" | "pause"; title: string; owner_id: number | null; duration_minutes: number | null; description?: string };

export const useStartMeeting = (id: number) => useGesture(id, () => api(`/recordings/${id}/meeting_start`, { method: "POST" }));
export const useEndMeeting = (id: number) => useGesture(id, () => api(`/recordings/${id}/meeting_end`, { method: "POST" }));
export const useAddPoint = (id: number) =>
  useGesture(id, (f: PointFields) => api<{ agenda_item: { id: number } }>(`/recordings/${id}/agenda_items`, { method: "POST", body: f }));
export const useEditPoint = (id: number) =>
  useGesture(id, ({ pointId, ...f }: Partial<PointFields> & { pointId: number }) => api(`/recordings/${id}/agenda_items/${pointId}`, { method: "PATCH", body: f }));
export const useRemovePoint = (id: number) => useGesture(id, (pointId: number) => api(`/recordings/${id}/agenda_items/${pointId}`, { method: "DELETE" }));
export const useReorderPoints = (id: number) =>
  useGesture(id, (ids: number[]) =>
    api(`/recordings/${id}/agenda_items/reorder`, { method: "PATCH", body: { order: ids.map((pointId, position) => ({ id: pointId, position })) } }),
  );
export const useCoverPoint = (id: number) =>
  useGesture(id, ({ pointId, covered }: { pointId: number; covered: boolean }) =>
    api(`/recordings/${id}/agenda_items/${pointId}/cover`, { method: covered ? "PATCH" : "DELETE" }),
  );
