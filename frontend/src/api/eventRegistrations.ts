import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, api } from "./client";

// Les inscriptions publiques d'un événement, côté équipe
// (app/controllers/api/v1/my_event_registrations_controller.rb) : la v1
// `schedule_entries/registrations` (la section de la fiche et le pointage).
// L'événement s'ouvre dans le hub de `?hub=` (X-Hub-Id), sinon celui de la session.

export type Attendance = "present" | "excused" | "absent";

export type Inscription = {
  id: number;
  full_name: string;
  email: string;
  phone: string | null;
  answers: { field_id: string; label: string; text: string }[];
  registered_label: string;
  attendance: Attendance;
  checked_in_label: string | null;
};

export type FormulaireInscription = {
  enabled: boolean;
  open: boolean;
  closed_reason: "disabled" | "cancelled" | "over" | null;
  status_label: string;
  can_toggle: boolean;
  public_url: string;
  edit_url: string;
  phone_shown: boolean;
  fields: { id: string; label: string }[];
};

export type EventRegistrations = {
  event: { id: number; title: string; url: string; hub_id: number | null; cancelled: boolean };
  form: FormulaireInscription | null;
  can_open: boolean;
  impersonation: boolean;
  registrations: Inscription[];
  cancelled: { id: number; full_name: string; email: string; cancelled_label: string }[];
  counts: { total: number; present: number; excused: number; to_thank: number };
  emails: string;
  thanks: { default_subject: string; default_body: string };
};

type Reponse = { event_registrations: EventRegistrations; notice?: string };

export const cleInscriptions = (id: string, hubId: number | null) => ["event-registrations", id, hubId] as const;

export function useEventRegistrations(id: string, hubId: number | null) {
  return useQuery({
    queryKey: cleInscriptions(id, hubId),
    queryFn: ({ signal }) => api<Reponse>(`/my/events/${encodeURIComponent(id)}/registrations`, { signal, hubId }).then((r) => r.event_registrations),
    enabled: /^\d+$/.test(id),
    retry: false,
  });
}

// Chaque geste rend la page entière : elle remplace celle du cache.
function useGeste<V>(id: string, hubId: number | null, requete: (v: V) => { chemin: string; method: "POST" | "PATCH" | "DELETE"; body?: unknown }) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: V) => {
      const r = requete(v);
      return api<Reponse>(`/my/events/${encodeURIComponent(id)}${r.chemin}`, { method: r.method, body: r.body, hubId });
    },
    onSuccess: (r) => client.setQueryData(cleInscriptions(id, hubId), r.event_registrations),
    // L'inscription n'existe plus (désinscrite ailleurs) : on relit la page.
    onError: (e) => {
      if (e instanceof ApiError && e.status === 404) void client.invalidateQueries({ queryKey: cleInscriptions(id, hubId) });
    },
  });
}

export const usePointer = (id: string, hubId: number | null) =>
  useGeste(id, hubId, (v: { registrationId: number; status: Attendance }) => ({
    chemin: `/registrations/${v.registrationId}/attendance`,
    method: "PATCH",
    body: { status: v.status },
  }));

export const useDesinscrire = (id: string, hubId: number | null) =>
  useGeste(id, hubId, (registrationId: number) => ({ chemin: `/registrations/${registrationId}`, method: "DELETE" }));

export const useRemercier = (id: string, hubId: number | null) =>
  useGeste(id, hubId, (v: { subject: string; body: string }) => ({ chemin: "/registrations/thank", method: "POST", body: v }));

export const useOuvrirFormulaire = (id: string, hubId: number | null) =>
  useGeste(id, hubId, (_: void) => ({ chemin: "/registration_form", method: "POST" }));

export const useBasculerFormulaire = (id: string, hubId: number | null) =>
  useGeste(id, hubId, (enabled: boolean) => ({ chemin: "/registration_form", method: "PATCH", body: { enabled } }));

// L'export CSV : lu avec le hub de la page, puis enregistré comme fichier.
export async function telechargerCsv(id: string, hubId: number | null): Promise<void> {
  const headers: Record<string, string> = { Accept: "text/csv" };
  if (hubId) headers["X-Hub-Id"] = String(hubId);
  const reponse = await fetch(`/api/v1/my/events/${encodeURIComponent(id)}/registrations/export`, { headers, credentials: "same-origin" });
  if (!reponse.ok) throw new ApiError(reponse.status, "export_failed");
  const nom = /filename="([^"]+)"/.exec(reponse.headers.get("Content-Disposition") ?? "")?.[1] ?? "inscriptions.csv";
  const blob = await reponse.blob();
  const lien = document.createElement("a");
  lien.href = URL.createObjectURL(blob);
  lien.download = nom;
  document.body.appendChild(lien);
  lien.click();
  lien.remove();
  window.setTimeout(() => URL.revokeObjectURL(lien.href), 4000);
}
