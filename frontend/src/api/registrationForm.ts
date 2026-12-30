import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// L'éditeur du formulaire d'inscription publique d'un événement
// (app/controllers/api/v1/my_event_registration_forms_controller.rb), d'après
// la v1 `schedule_entries/registration_forms/edit`. L'événement s'ouvre dans le
// hub de `?hub=` (X-Hub-Id), sinon celui de la session.

export type PersonalField = { id?: string; kind: string; label: string; help: string; required: boolean; options: string[] };

export type FormEditor = {
  event: { id: number; title: string; url: string; hub_id: number | null; cancelled: boolean };
  persisted: boolean;
  preview_url: string | null;
  title: string;
  description_html: string;
  phone_requirement: string;
  fields: (PersonalField & { id: string })[];
  submit_label: string;
  thank_you_title: string;
  thank_you_message_html: string;
  practical_info_html: string;
  enabled: boolean;
  kinds: { value: string; label: string; choice: boolean }[];
  phone_requirements: { value: string; label: string }[];
  max_fields: number;
  placeholders: { title: string; submit_label: string; thank_you_title: string; thank_you_message: string; description: string; practical_info: string };
};

export type FormSending = {
  title: string;
  description: string;
  phone_requirement: string;
  fields: PersonalField[];
  submit_label: string;
  thank_you_title: string;
  thank_you_message: string;
  practical_info: string;
  enabled: boolean;
};

export type FieldRefusal = { index: number; attribute: "label" | "options"; message: string };

const key = (id: string, hubId: number | null) => ["registration-form-editor", id, hubId] as const;
const path = (id: string) => `/my/events/${encodeURIComponent(id)}/registration_form/editor`;

export function useFormEditor(id: string, hubId: number | null) {
  return useQuery({
    queryKey: key(id, hubId),
    queryFn: ({ signal }) => api<{ registration_form: FormEditor }>(path(id), { signal, hubId }).then((r) => r.registration_form),
    enabled: /^\d+$/.test(id),
    retry: false,
    // Un éditeur travaille sur une copie : relire sous les doigts ne servirait à rien.
    refetchOnWindowFocus: false,
  });
}

export function useSaveForm(id: string, hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: FormSending) =>
      api<{ registration_form: FormEditor; notice: string }>(path(id), { method: "PATCH", body: v, hubId }),
    onSuccess: (r) => {
      client.setQueryData(key(id, hubId), r.registration_form);
      void client.invalidateQueries({ queryKey: ["event-registrations", id] });
    },
  });
}
