import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/notebooks et /my/notebooks/:id (app/models/carnets_membre.rb) :
// les carnets de l'Espace Membre, pour MA fiche membre, tous hubs (aucun
// X-Hub-Id). Les phrases arrivent écrites, dans les clés `carnets.*` de la v1.
// Le PDF et la couverture sont servis par le portail (/my/notebooks/:id/…).

export type CarteCarnet = {
  id: number;
  titre: string;
  auteurs: string | null;
  en_ligne: string;
  description_html: string;
  couverture: string | null;
};

export type Proposition = {
  id: number;
  titre: string;
  etape: string;
  etat: string;
  etapes: string[] | null;
  atteinte: number | null;
  mot: string | null;
  // Retirer, envoyer son document : des gestes de la v1 pour l'instant.
  geste: string | null;
};

export type Carnets = {
  gerer: boolean;
  atelier: number | null;
  demandes_ouvertes: number;
  carnets: CarteCarnet[];
  propositions: Proposition[];
};

export type Merci =
  | { etat: "sans_auteur"; compte: string | null }
  | { etat: "fait" | "indisponible"; compte: string | null; texte: string }
  | { etat: "sans_portefeuille"; compte: string | null; texte: string; portefeuille: string }
  | { etat: "ouvert"; compte: string | null; invite: string; bouton: string; confirmer: string; aide: string };

export type Liseuse = CarteCarnet & { document_url: string; merci: Merci };

export const cleCarnets = ["my-notebooks"];

export function useCarnets() {
  return useQuery({ queryKey: cleCarnets, queryFn: ({ signal }) => api<{ notebooks: Carnets }>("/my/notebooks", { signal }).then((r) => r.notebooks) });
}

export function useCarnet(id: string | undefined) {
  return useQuery({
    queryKey: [...cleCarnets, id],
    enabled: !!id,
    // Chaque ouverture compte une lecture : pas de relecture en tâche de fond.
    staleTime: Infinity,
    refetchOnWindowFocus: false,
    queryFn: ({ signal }) => api<{ notebook: Liseuse }>(`/my/notebooks/${id}`, { signal }).then((r) => r.notebook),
  });
}

export function useRemercier(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ notebook: Liseuse; message: string }>(`/my/notebooks/${id}/thank`, { method: "POST" }),
    onSuccess: ({ notebook }) => client.setQueryData([...cleCarnets, String(id)], notebook),
  });
}
