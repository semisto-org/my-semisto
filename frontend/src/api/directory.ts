import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/directory et /my/directory/:id (app/models/member_directory.rb) :
// l'annuaire de l'Espace Membre, les membres qui ont choisi d'y figurer, tous
// hubs. Réservé aux membres de l'association (403 not_a_member).

export type MemberCard = {
  id: number;
  name: string;
  letter: string;
  city: string | null;
  // La commune (dernier morceau de la ville) : la carte la montre, jamais l'adresse.
  municipality: string | null;
  // Le nom de la commune normalisé par le serveur : la seule clé de regroupement de la carte.
  municipality_key: string | null;
  bio: string | null;
  skills: string[];
  color: string;
  initials: string;
  avatar_url: string | null;
  position: [number, number] | null;
};

export type Directory = {
  stats: { members: number; municipalities: number };
  directory_invitation: boolean;
  me: { id: number; municipality: string | null; municipality_key: string | null; position: [number, number] | null };
  popular: { label: string; number: number; key: string }[];
  members: MemberCard[];
};

export type MemberRecord = MemberCard & {
  bio_html: string | null;
  email: string;
  phone: string | null;
  dialable: string | null;
  linkedin: string | null;
  activities: { id: number; name: string; dates: string; color: string }[];
  semos: boolean;
};

export const directoryKey = ["my-directory"] as const;

export function useDirectory() {
  return useQuery<Directory>({
    queryKey: directoryKey,
    queryFn: ({ signal }) => api<{ directory: Directory }>("/my/directory", { signal }).then((r) => r.directory),
  });
}

export function useMemberRecord(id: number) {
  return useQuery<MemberRecord>({
    queryKey: [...directoryKey, id],
    queryFn: ({ signal }) => api<{ member: MemberRecord }>(`/my/directory/${id}`, { signal }).then((r) => r.member),
  });
}
