import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// « Mon profil » et « Ma carte de membre » de l'Espace Membre v2
// (app/controllers/api/v1/my_profile_controller.rb et my_member_card_controller.rb) :
// MA fiche membre, ses interrupteurs, et la carte faite à mon image.

export type MemberProfile = {
  id: number;
  name: string | null;
  first_name: string | null;
  last_name: string | null;
  email: string;
  phone: string | null;
  city: string | null;
  located: boolean;
  linkedin_url: string | null;
  bio_html: string;
  expertise: string[];
  avatar: { url: string | null; initials: string; color: string };
  visible_in_directory: boolean;
  asbl_member: boolean;
  internship: { available: boolean; status: string; location_missing: boolean } | null;
  heroes: { shown: boolean; status: string } | null;
};

export type ProfileChanges = Partial<{
  first_name: string;
  last_name: string;
  bio: string;
  email: string;
  phone: string;
  city: string;
  linkedin_url: string;
  expertise: string[];
  avatar: string;
}>;

export type Choice = { key: string; label: string };

export type MemberCard = {
  name: string | null;
  initials: string;
  color: string;
  avatar_url: string | null;
  plant: string;
  fruit: string;
  sentence: string | null;
  show_stamps: boolean;
  show_semos: boolean;
  status: string;
  since: string | null;
  number: string;
  hubs: string[];
  valid: string;
  semos: string | null;
  qr_svg: string | null;
  stamps: { pole: string; label: string }[];
  choices: { plants: Choice[]; fruits: Choice[]; max_sentence: number };
  can_edit: boolean;
};

export type CardChanges = Partial<{
  card_plant: string;
  card_fruit: string;
  card_phrase: string;
  card_show_stamps: boolean;
  card_show_semos: boolean;
}>;

const PROFILE = ["my-profile"] as const;
const CARD = ["my-card"] as const;

export function useMemberProfile() {
  return useQuery<MemberProfile>({
    queryKey: PROFILE,
    queryFn: ({ signal }) => api<{ member_profile: MemberProfile }>("/my/profile", { signal }).then((r) => r.member_profile),
  });
}

type ProfileAnswer = { member_profile: MemberProfile; notice: string; badge_won?: boolean };

// Chaque geste rend la fiche à jour : elle remplace le cache, et ce qui la
// montre ailleurs (l'accueil, l'annuaire, la carte, mon nom en haut) se relit.
function useProfileWrite<V>(call: (v: V) => Promise<ProfileAnswer>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: (r) => {
      client.setQueryData(PROFILE, r.member_profile);
      void client.invalidateQueries({ queryKey: CARD });
      void client.invalidateQueries({ queryKey: ["my-directory"] });
      void client.invalidateQueries({ queryKey: ["member-home"] });
      void client.invalidateQueries({ queryKey: ["me"] });
    },
  });
}

export const useUpdateProfile = () => useProfileWrite((v: ProfileChanges) => api<ProfileAnswer>("/my/profile", { method: "PATCH", body: v }));
export const useRemoveProfileAvatar = () => useProfileWrite(() => api<ProfileAnswer>("/my/profile/avatar", { method: "DELETE" }));
export const useDirectoryVisibility = () =>
  useProfileWrite((visible: boolean) => api<ProfileAnswer>("/my/profile/visibility", { method: "PATCH", body: { visible_in_directory: visible } }));
export const useInternship = () =>
  useProfileWrite((available: boolean) => api<ProfileAnswer>("/my/profile/internship", { method: "PATCH", body: { available } }));
export const useHeroesShown = () => useProfileWrite((shown: boolean) => api<ProfileAnswer>("/my/profile/heroes", { method: "PATCH", body: { shown } }));

export function useMemberCard() {
  return useQuery<MemberCard>({
    queryKey: CARD,
    queryFn: ({ signal }) => api<{ member_card: MemberCard }>("/my/card", { signal }).then((r) => r.member_card),
  });
}

export function useUpdateCard() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: CardChanges) => api<{ member_card: MemberCard; notice: string }>("/my/card", { method: "PATCH", body: v }),
    onSuccess: (r) => client.setQueryData(CARD, r.member_card),
  });
}

// « Me déconnecter » (v1 DELETE /my/logout) : le portail et la session de l'app
// se ferment ; l'écran part vers `redirect`, la connexion du portail.
export const disconnectSelf = () => api<{ redirect: string }>("/my/session", { method: "DELETE" });
