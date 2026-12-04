import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/directory et /my/directory/:id (app/models/annuaire_membres.rb) :
// l'annuaire de l'Espace Membre, les membres qui ont choisi d'y figurer, tous
// hubs. Réservé aux membres de l'association (403 not_a_member).

export type CarteMembre = {
  id: number;
  nom: string;
  lettre: string;
  ville: string | null;
  // La commune (dernier morceau de la ville) : la carte la montre, jamais l'adresse.
  commune: string | null;
  // Le nom de la commune normalisé par le serveur : la seule clé de regroupement de la carte.
  cle_commune: string | null;
  bio: string | null;
  competences: string[];
  couleur: string;
  initiales: string;
  avatar_url: string | null;
  position: [number, number] | null;
};

export type Annuaire = {
  stats: { membres: number; communes: number };
  invitation_annuaire: boolean;
  moi: { id: number; commune: string | null; cle_commune: string | null; position: [number, number] | null };
  populaires: { libelle: string; nombre: number; cle: string }[];
  membres: CarteMembre[];
};

export type FicheMembre = CarteMembre & {
  bio_html: string | null;
  email: string;
  telephone: string | null;
  tel: string | null;
  linkedin: string | null;
  activites: { id: number; nom: string; dates: string; couleur: string }[];
  semos: boolean;
};

export const cleAnnuaire = ["my-directory"] as const;

export function useAnnuaire() {
  return useQuery<Annuaire>({
    queryKey: cleAnnuaire,
    queryFn: ({ signal }) => api<{ directory: Annuaire }>("/my/directory", { signal }).then((r) => r.directory),
  });
}

export function useFicheMembre(id: number) {
  return useQuery<FicheMembre>({
    queryKey: [...cleAnnuaire, id],
    queryFn: ({ signal }) => api<{ member: FicheMembre }>(`/my/directory/${id}`, { signal }).then((r) => r.member),
  });
}
