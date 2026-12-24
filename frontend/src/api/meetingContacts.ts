import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Cités dans cette réunion » (CRM lot 4, 2026-12-24): the hub's contacts named
// in the minutes and the points, to attach the meeting to their card.
export type MeetingContact = {
  id: number;
  name: string;
  kind: "person" | "organisation";
  url: string;
  excerpt: string | null;
  attached: boolean;
};

const key = (id: number) => ["meetings", id, "contacts"] as const;

export const useMeetingContacts = (id: number, enabled: boolean) =>
  useQuery({
    queryKey: key(id),
    queryFn: ({ signal }) =>
      api<{ meeting_contacts: MeetingContact[] }>(
        `/my/meetings/${id}/contacts`,
        { signal },
      ).then((r) => r.meeting_contacts),
    enabled,
  });

export function useAttachMeetingContact(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (contactId: number) =>
      api(`/my/meetings/${id}/contacts/${contactId}/attach`, {
        method: "POST",
      }),
    onSuccess: (_r, contactId) =>
      client.setQueryData<MeetingContact[]>(key(id), (list) =>
        list?.map((c) => (c.id === contactId ? { ...c, attached: true } : c)),
      ),
  });
}
