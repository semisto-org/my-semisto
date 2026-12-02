import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";

// Le « Prix » d'une session Academy (GET /my/academy/sessions/:id/prix), d'après
// la section « Prix » de l'écran v1 `trainings#edit`. Garde de l'onglet Réglages :
// membre du projet, sans grant `academio`. Les écritures passent par les portes
// existantes : PATCH /projects/:id/training (prix de base, acompte, TVA,
// intitulé), POST /participant_lists/:id/participant_categories, PATCH et
// DELETE /participant_categories/:id (ids de recording), et les packs sous
// /participant_lists/:id/training_packs (créer, corriger, supprimer, sélections).

export type Tarif = { id: number; libelle: string; prix_cents: number; acompte_cents: number };
export type AutreTarif = Tarif & { quota: number | null; suppression: string | null };

export type TarifPack = { categorie_id: number; libelle: string; prix_cents: number };
export type Pack = {
  id: number;
  nom: string;
  prix_cents: number;
  acompte_cents: number;
  economie_cents: number;
  au_lieu_de_cents: number;
  places: number;
  composition: { categorie_id: number; libelle: string; quantite: number }[];
  ventes: number;
  recette_cents: number;
  selections: { id: number; nom: string }[];
};

export type PagePrix = {
  id: number;
  projet_id: number;
  entete: EnteteSessionApi;
  base: Tarif | null;
  tva: number | null;
  libelle_defaut: string;
  autres_tarifs: AutreTarif[];
  tarifs_pack: TarifPack[];
  packs: Pack[];
  participants: { id: number; nom: string }[];
  calcul_url: string;
};

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);

export function usePrix(id: string | undefined) {
  return useQuery({
    queryKey: ["academy", "prix", id] as const,
    queryFn: ({ signal }) =>
      api<{ academy_session_prix: PagePrix }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/prix`, { signal }).then((r) => r.academy_session_prix),
    enabled: valide(id),
    retry: false,
  });
}

// Les champs d'un tarif tels que l'API les lit : des euros en texte, une clé
// vide efface (acompte → 0, quota → illimité).
export type ChampsTarif = { label: string; price_euros: string; deposit_euros: string; quota: string };

export type GestePrix =
  | { geste: "prix"; champs: { price_euros: string; deposit_euros: string; vat_rate: string; price_label: string } }
  | { geste: "ajouter"; champs: ChampsTarif }
  | { geste: "tarif"; id: number; champs: ChampsTarif }
  | { geste: "supprimer"; id: number }
  // `items` : { id du tarif (categorie_id) : quantité }, 0 retire le tarif du pack.
  | { geste: "pack"; champs: ChampsPack }
  | { geste: "pack_modifier"; id: number; champs: ChampsPack }
  | { geste: "pack_supprimer"; id: number }
  | { geste: "selection"; id: number; participant_id: number }
  | { geste: "selection_retirer"; id: number; selection: number };

export type ChampsPack = { name: string; price_euros: string; deposit_euros: string; items?: Record<string, number> };

function appel(page: Pick<PagePrix, "id" | "projet_id">, g: GestePrix) {
  switch (g.geste) {
    case "prix":
      return api(`/projects/${page.projet_id}/training`, { method: "PATCH", body: g.champs });
    case "ajouter":
      return api(`/participant_lists/${page.id}/participant_categories`, { method: "POST", body: g.champs });
    case "tarif":
      return api(`/participant_categories/${g.id}`, { method: "PATCH", body: g.champs });
    case "supprimer":
      return api<{ message: string }>(`/participant_categories/${g.id}`, { method: "DELETE" });
    case "pack":
      return api(`/participant_lists/${page.id}/training_packs`, { method: "POST", body: g.champs });
    case "pack_modifier":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}`, { method: "PATCH", body: g.champs });
    case "pack_supprimer":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}`, { method: "DELETE" });
    case "selection":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}/selections`, { method: "POST", body: { participant_id: g.participant_id } });
    case "selection_retirer":
      return api(`/participant_lists/${page.id}/training_packs/${g.id}/selections/${g.selection}`, { method: "DELETE" });
  }
}

// La relecture fait partie du geste : le prix s'affiche aussi sur l'onglet
// Inscrit·es et dans les Réglages, tout l'Academy se relit.
export function useGestePrix(page: Pick<PagePrix, "id" | "projet_id">) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GestePrix) => appel(page, g) as Promise<unknown>,
    onSettled: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}
