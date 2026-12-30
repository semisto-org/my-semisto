import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { ActiviteDuProjet, LienActivite } from "./projectActivity";
import type { PoleProjet } from "./myProjects";

// GET /api/v1/my/hub/essentials et /my/projects/:id/essentials : « L'essentiel »
// d'une période (app/models/essentiel_de_la_periode.rb, calcul v1
// `Reports::ActivityDigest`) : messages publiés, événements tenus, tâches
// terminées par projet, heures prestées par personne.

export type Personne = { id: number; name: string };
export type PastilleProjet = { id: number; name: string; pole: PoleProjet | null };

export type MessagePublie = {
  recording_id: number;
  titre: string;
  auteur: Personne | null;
  date: string; // AAAA-MM-JJ
  extrait: string | null;
  commentaires: number;
  projet: PastilleProjet;
  lien: LienActivite;
};

export type EvenementTenu = {
  recording_id: number;
  titre: string;
  date: string;
  toute_la_journee: boolean;
  debut: string | null; // HH:MM
  fin: string | null;
  lieu: string | null;
  projet: PastilleProjet;
  personnes: Personne[];
  presents: boolean; // vrai : les présents réels ; faux : les personnes invitées
  lien: LienActivite;
};

export type TacheTerminee = { recording_id: number; titre: string; terminee_le: string; par: Personne | null; lien: LienActivite };

export type HeuresDeLaPersonne = {
  personne: Personne;
  heures: number;
  heures_label: string;
  projets: { id: number; name: string; heures: number; heures_label: string }[];
};

export type Essentiel = {
  periode: number;
  periodes: number[];
  du: string;
  au: string;
  vide: boolean;
  compteurs: { messages: number; evenements: number; taches: number; heures: number; heures_label: string; personnes_heures: number };
  taches_par_projet_max: number;
  messages: MessagePublie[];
  evenements: EvenementTenu[];
  taches: { projet: PastilleProjet; taches: TacheTerminee[] }[];
  heures: HeuresDeLaPersonne[];
};

export type EssentielDuHub = Essentiel & {
  filtres: { project_id: number | null; person_id: number | null };
  projets: PastilleProjet[];
  personnes: Personne[];
};

export type EssentielDUnProjet = Essentiel & Pick<ActiviteDuProjet, "projet" | "onglets">;

export function useEssentielDuHub(filtres: { periode: string; projet: string; personne: string }) {
  return useQuery<EssentielDuHub>({
    queryKey: ["hub-essentiel", filtres.periode, filtres.projet, filtres.personne],
    placeholderData: keepPreviousData,
    queryFn: ({ signal }) => {
      const params = new URLSearchParams();
      if (filtres.periode) params.set("period", filtres.periode);
      if (filtres.projet) params.set("project_id", filtres.projet);
      if (filtres.personne) params.set("person_id", filtres.personne);
      const query = params.size ? `?${params}` : "";
      return api<{ hub_essentiel: EssentielDuHub }>(`/my/hub/essentials${query}`, { signal }).then((r) => r.hub_essentiel);
    },
  });
}

export function useEssentielDUnProjet(id: number, periode: string) {
  return useQuery<EssentielDUnProjet>({
    queryKey: ["project-essentiel", id, periode],
    enabled: Number.isInteger(id) && id > 0,
    // Changer de période garde l'écran ; changer de projet ne montre jamais les chiffres d'un autre.
    placeholderData: (precedent, requetePrecedente) => (requetePrecedente?.queryKey[1] === id ? precedent : undefined),
    queryFn: ({ signal }) => {
      const query = periode ? `?${new URLSearchParams({ period: periode })}` : "";
      return api<{ project_essentiel: EssentielDUnProjet }>(`/my/projects/${id}/essentials${query}`, { signal }).then((r) => r.project_essentiel);
    },
  });
}
