import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, api } from "./client";

// « Mon adhésion », le troisième onglet de « Mon profil » (Espace Membre v2,
// app/controllers/api/v1/my_membership_controller.rb) : mes adhésions à
// l'association, leur cotisation, devenir effectif, et les AG de mes périodes.

export type Membership = {
  id: number;
  hub: string | null;
  type: "adherent" | "effectif";
  type_label: string;
  joined_on: string | null;
  effectif_since: string | null;
  fee: string;
  pay: { url: string; label: string } | null;
  full_member_request: { pending: string | null } | null;
};

export type Assembly = { id: number; date: string; title: string | null; documents: string | null; url: string };

export type MemberMembership = { enrollments: Membership[]; assemblies: Assembly[]; can_request: boolean };

const MEMBERSHIP = ["my-membership"] as const;

export function useMemberMembership() {
  return useQuery<MemberMembership>({
    queryKey: MEMBERSHIP,
    queryFn: ({ signal }) => api<{ member_membership: MemberMembership }>("/my/membership", { signal }).then((r) => r.member_membership),
  });
}

export function useFullMemberRequest() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { enrollment_id: number; motivation: string }) =>
      api<{ member_membership: MemberMembership; notice: string }>("/my/membership/full_member_request", { method: "POST", body: v }),
    onSuccess: (r) => client.setQueryData(MEMBERSHIP, r.member_membership),
    // La demande existait déjà (un autre onglet, un double envoi) : on relit
    // l'adhésion, et l'écran montre la demande en attente.
    onError: (e) => {
      if (e instanceof ApiError && (e.code === "request_pending" || e.code === "already_effectif")) void client.invalidateQueries({ queryKey: MEMBERSHIP });
    },
  });
}

// La motivation, comme le modèle (`EffectifRequest::MOTIVATION_MAX`).
export const MOTIVATION_MAX = 2000;
