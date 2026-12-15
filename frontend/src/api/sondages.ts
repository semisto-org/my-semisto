import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les Sondages des Outils d'équipe (GET /my/sondages, GET /my/sondages/{id}),
// dans le hub courant, avec la règle de l'écran v1 : tout membre lit ;
// clôturer, rouvrir et supprimer restent à qui le sondage dit `gerable`
// (l'auteur, un admin du hub, la coordination Academy), 403
// `poll_managers_only` sinon. Les types suivent les entrées OpenAPI.

export type Sorte = "dates" | "questions";
export type Choix = "yes" | "maybe" | "no";

export type SondageResume = {
  id: number;
  titre: string;
  sorte: Sorte;
  sorte_libelle: string;
  ouvert: boolean;
  etat_libelle: string;
  lignes_libelle: string;
  jusqu_au: string | null;
  reponses: number;
  reponses_libelle: string;
  url: string;
};

export type ListeSondages = {
  compte: string;
  sous_titre: string;
  actions: { nouveau: string; outils: string };
  sondages: SondageResume[];
};

export type Colonne = { id: number; jour: string; date: string; heures: string | null; en_tete: boolean; oui: number; peut_etre: number };

export type Sondage = {
  id: number;
  titre: string;
  sorte: Sorte;
  sorte_libelle: string;
  ouvert: boolean;
  etat_libelle: string;
  description: string | null;
  reponses: number;
  reponses_libelle: string;
  echeance: string | null;
  lien_public: string;
  // La personne connectée a déjà répondu : le grand bouton devient « Modifier ma réponse ».
  j_ai_repondu: boolean;
  gerable: boolean;
  liens: { modifier: string; outils: string };
  suppression: { titre: string; impact: string };
  dates: { colonnes: Colonne[]; lignes: { id: number; nom: string; choix: Choix[] }[] } | null;
  questions: { id: number; libelle: string; reponses: { id: number; nom: string; texte: string }[] }[] | null;
  invites: { id: number; nom: string; a_repondu: boolean }[];
};

export function useSondages() {
  return useQuery<ListeSondages>({
    queryKey: ["sondages"],
    queryFn: ({ signal }) => api<{ sondages: ListeSondages }>("/my/sondages", { signal }).then((r) => r.sondages),
  });
}

export function useSondage(id: string | undefined) {
  return useQuery<Sondage>({
    queryKey: ["sondages", id],
    queryFn: ({ signal }) => api<{ sondage: Sondage }>(`/my/sondages/${id}`, { signal }).then((r) => r.sondage),
    enabled: Boolean(id && /^\d+$/.test(id)),
  });
}

// Clôturer ou rouvrir : la fiche relue revient dans la réponse.
export function useBasculerSondage(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (geste: "close" | "reopen") =>
      api<{ sondage: Sondage; message: string }>(`/my/sondages/${id}/${geste}`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData(["sondages", String(id)], r.sondage);
      void client.invalidateQueries({ queryKey: ["sondages"], exact: true });
    },
  });
}

export function useSupprimerSondage(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ message: string }>(`/my/sondages/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: ["sondages", String(id)] });
      void client.invalidateQueries({ queryKey: ["sondages"], exact: true });
    },
  });
}

// Le formulaire (GET /my/sondages/new?kind=, GET /my/sondages/{id}/edit).
export type Ligne = { id: number | null; date: string | null; debut: string; fin: string; libelle: string };

export type Formulaire = {
  id: number | null;
  sorte: Sorte | null;
  sorte_libelle: string | null;
  titre: string;
  description: string;
  date_limite: string | null;
  lignes: Ligne[];
  invites: number[];
  candidats: { id: number; libelle: string }[];
  avertissement: string | null;
  sortes: { cle: Sorte; libelle: string; aide: string }[];
  textes: { titre_exemple: string; lignes: string; lignes_aide: string; ajouter: string } | null;
  liens: { retour: string; outils: string };
};

export function useFormulaireSondage(cle: { sorte: string | null } | { id: string | undefined }) {
  const chemin = "id" in cle ? `/my/sondages/${cle.id}/edit` : `/my/sondages/new${cle.sorte ? `?kind=${encodeURIComponent(cle.sorte)}` : ""}`;
  return useQuery<Formulaire>({
    queryKey: ["sondages", "formulaire", chemin],
    queryFn: ({ signal }) => api<{ formulaire: Formulaire }>(chemin, { signal }).then((r) => r.formulaire),
    enabled: !("id" in cle) || Boolean(cle.id && /^\d+$/.test(cle.id)),
    // Un formulaire se relit à chaque ouverture : les lignes et les invités ont pu changer.
    gcTime: 0,
  });
}

export type Envoi = {
  kind?: Sorte;
  title: string;
  description: string;
  closes_on: string;
  items: { id?: number; date?: string; start_time?: string; end_time?: string; label?: string }[];
  member_ids: number[];
};

export function useEnregistrerSondage(id: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: Envoi) =>
      api<{ sondage: Sondage; message: string }>(id ? `/my/sondages/${id}` : "/my/sondages", { method: id ? "PATCH" : "POST", body: corps }),
    onSuccess: (r) => {
      client.setQueryData(["sondages", String(r.sondage.id)], r.sondage);
      void client.invalidateQueries({ queryKey: ["sondages"], exact: true });
    },
  });
}
