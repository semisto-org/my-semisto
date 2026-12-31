import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";

// Les volets de réglage de Semisto Experience dans l'Academy : les
// formateur·rices invité·es (GET /my/academy/experience/trainers), la
// convention (…/convention) et la répartition (…/repartition), réservés à la
// lentille `academio`. Les gestes passent par les routes de la lentille déjà
// là (`/academio/experience_trainers`, `/academio/experience_agreements`,
// `/academio/experience_share_rules`). Les types suivent les entrées OpenAPI.

type Panes = { tabs: Tab[]; subtabs: Tab[]; panes: Tab[] };

export type Trainer = {
  id: number;
  name: string;
  email: string | null;
  membership: { key: "member" | "requested" | "none"; label: string };
  proposals: number;
  proposals_label: string | null;
  invitation_sent_on: string | null;
  link: string;
};

export type TrainerPage = Panes & { trainers: Trainer[]; candidates: { id: number; name: string }[]; public_link: string };

export type AgreementPage = Panes & {
  in_force: { version: number; since: string; body_html: string } | null;
  versions: { version: number; date: string; by: string | null }[];
};

export type BreakdownPage = Panes & {
  in_force: { label: string; since: string; pot: string } | null;
  template: { since: string; trainer: number; pole: number; project: number; pot_id: number | null };
  projects: { id: number; name: string }[];
  without_pot: string;
  history: { id: number; label: string; since: string; pot: string | null }[];
};

const KEY = ["academy", "experience"] as const;

export function useTrainerPage(enabled = true) {
  return useQuery({
    queryKey: [...KEY, "formateurs"],
    queryFn: () => api<{ academy_experience_trainers: TrainerPage }>("/my/academy/experience/trainers").then((r) => r.academy_experience_trainers),
    enabled,
  });
}

export function useAgreementPage(enabled = true) {
  return useQuery({
    queryKey: [...KEY, "convention"],
    queryFn: () => api<{ academy_experience_agreement: AgreementPage }>("/my/academy/experience/convention").then((r) => r.academy_experience_agreement),
    enabled,
  });
}

export function useBreakdownPage(enabled = true) {
  return useQuery({
    queryKey: [...KEY, "repartition"],
    queryFn: () => api<{ academy_experience_breakdown: BreakdownPage }>("/my/academy/experience/share-rules").then((r) => r.academy_experience_breakdown),
    enabled,
  });
}

function useWriting<V, R = unknown>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    // Les volets et les dates (une proposition affiche sa convention et son formateur).
    onSuccess: () => client.invalidateQueries({ queryKey: [...KEY] }),
  });
}

type RenderTrainer = { experience_trainer: { id: number; name: string; email: string | null } };

export type Invitation = { contact_id: number } | { first_name: string; last_name: string; email: string };

export const useInvite = () => useWriting<Invitation, RenderTrainer>((v) => api("/academio/experience_trainers", { method: "POST", body: v }));

export const useSendLink = () =>
  useWriting<number, RenderTrainer>((id) => api(`/academio/experience_trainers/${id}/send_invitation`, { method: "POST" }));

export const useNewLink = () =>
  useWriting<number, RenderTrainer>((id) => api(`/academio/experience_trainers/${id}/regenerate_link`, { method: "POST" }));

export const usePublishAgreement = () =>
  useWriting<string, { experience_agreement: { version: number } }>((body) => api("/academio/experience_agreements", { method: "POST", body: { body } }));

export type WrittenRule = {
  effective_from: string;
  trainer_percent: number;
  pole_percent: number;
  project_percent: number;
  pot_project_id: number | null;
};

export const usePublishBreakdown = () =>
  useWriting<WrittenRule, { experience_share_rule: { trainer_percent: number; pole_percent: number; project_percent: number } }>((r) =>
    api("/academio/experience_share_rules", { method: "POST", body: r }),
  );
