import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// Les volets de réglage de Semisto Experience dans l'Academy : les
// formateur·rices invité·es (GET /my/academy/experience/formateurs), la
// convention (…/convention) et la répartition (…/repartition), réservés à la
// lentille `academio`. Les gestes passent par les routes de la lentille déjà
// là (`/academio/experience_trainers`, `/academio/experience_agreements`,
// `/academio/experience_share_rules`). Les types suivent les entrées OpenAPI.

type Volets = { onglets: Onglet[]; sous_onglets: Onglet[]; volets: Onglet[] };

export type Formateur = {
  id: number;
  nom: string;
  email: string | null;
  adhesion: { cle: "member" | "requested" | "none"; libelle: string };
  propositions: number;
  propositions_libelle: string | null;
  invitation_envoyee_le: string | null;
  lien: string;
};

export type PageFormateurs = Volets & { formateurs: Formateur[]; candidats: { id: number; nom: string }[]; lien_public: string };

export type PageConvention = Volets & {
  en_vigueur: { version: number; depuis: string; corps_html: string } | null;
  versions: { version: number; date: string; par: string | null }[];
};

export type PageRepartition = Volets & {
  en_vigueur: { libelle: string; depuis: string; pot: string } | null;
  modele: { depuis: string; formateur: number; pole: number; projet: number; pot_id: number | null };
  projets: { id: number; nom: string }[];
  sans_pot: string;
  historique: { id: number; libelle: string; depuis: string; pot: string | null }[];
};

const CLE = ["academy", "experience"] as const;

export function usePageFormateurs(enabled = true) {
  return useQuery({
    queryKey: [...CLE, "formateurs"],
    queryFn: () => api<{ academy_experience_formateurs: PageFormateurs }>("/my/academy/experience/formateurs").then((r) => r.academy_experience_formateurs),
    enabled,
  });
}

export function usePageConvention(enabled = true) {
  return useQuery({
    queryKey: [...CLE, "convention"],
    queryFn: () => api<{ academy_experience_convention: PageConvention }>("/my/academy/experience/convention").then((r) => r.academy_experience_convention),
    enabled,
  });
}

export function usePageRepartition(enabled = true) {
  return useQuery({
    queryKey: [...CLE, "repartition"],
    queryFn: () => api<{ academy_experience_repartition: PageRepartition }>("/my/academy/experience/repartition").then((r) => r.academy_experience_repartition),
    enabled,
  });
}

function useEcriture<V, R = unknown>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    // Les volets et les dates (une proposition affiche sa convention et son formateur).
    onSuccess: () => client.invalidateQueries({ queryKey: [...CLE] }),
  });
}

type FormateurRendu = { experience_trainer: { id: number; name: string; email: string | null } };

export type Invitation = { contact_id: number } | { first_name: string; last_name: string; email: string };

export const useInviter = () => useEcriture<Invitation, FormateurRendu>((v) => api("/academio/experience_trainers", { method: "POST", body: v }));

export const useEnvoyerLien = () =>
  useEcriture<number, FormateurRendu>((id) => api(`/academio/experience_trainers/${id}/send_invitation`, { method: "POST" }));

export const useNouveauLien = () =>
  useEcriture<number, FormateurRendu>((id) => api(`/academio/experience_trainers/${id}/regenerate_link`, { method: "POST" }));

export const usePublierConvention = () =>
  useEcriture<string, { experience_agreement: { version: number } }>((body) => api("/academio/experience_agreements", { method: "POST", body: { body } }));

export type RegleEcrite = {
  effective_from: string;
  trainer_percent: number;
  pole_percent: number;
  project_percent: number;
  pot_project_id: number | null;
};

export const usePublierRepartition = () =>
  useEcriture<RegleEcrite, { experience_share_rule: { trainer_percent: number; pole_percent: number; project_percent: number } }>((r) =>
    api("/academio/experience_share_rules", { method: "POST", body: r }),
  );
