import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { FilDuRecording } from "./recordingThread";

// Le Playbook du hub courant (app/models/playbook_vue.rb), ce que lisent les
// écrans v1 /playbook, /playbook/chapters/:id, /playbook/pages/:id et son
// historique :
//   · GET  /my/playbook : l'accueil (pages clés à lire, sommaire) ;
//   · GET  /my/playbook/chapters/:id : un chapitre et ses pages ;
//   · GET  /my/playbook/pages/:id : une page, son fil ; l'ouvrir compte une visite ;
//   · GET  /my/playbook/pages/:id/history : ses versions ;
//   · POST /my/playbook/pages/:id/read : « J'ai lu » sur une page clé.
// Les libellés arrivent écrits (i18n de la v1) ; `corps_html` et
// `description_html` sont rendus et assainis côté serveur. Les écrans
// d'écriture restent en v1 : leurs adresses arrivent dans `v1`.

export type Statut = { cle: "draft" | "review" | "published"; libelle: string };
export type Personne = { id: number; nom: string; avatar_url: string | null };
export type LienPage = { id: number; titre: string; lien: string };

export type Sommaire = {
  chapitres: { id: number; titre: string; lien: string; pages: (LienPage & { statut: Statut | null })[] }[];
  v1: LiensGestion;
};
export type LiensGestion = { nouveau_chapitre: string; corbeille: string } | null;

export type AccueilPlaybook = {
  sommaire: Sommaire;
  a_lire: LienPage[];
  a_lire_titre: string | null;
  v1: LiensGestion;
};

export type ChapitrePlaybook = {
  sommaire: Sommaire;
  id: number;
  titre: string;
  description_html: string | null;
  coauteurs: Personne[];
  pages: (LienPage & { statut: Statut | null; cle: boolean; auteurs: string })[];
  v1: { nouvelle_page: string | null; modifier: string | null };
};

export type PagePlaybook = {
  sommaire: Sommaire;
  id: number;
  titre: string;
  chapitre: { id: number; titre: string; lien: string };
  auteurs: Personne[];
  mis_a_jour: string;
  historique: { libelle: string; lien: string } | null;
  statut: Statut | null;
  revision: { texte: string; echue: boolean } | null;
  corps_html: string | null;
  page_cle: { lue: string | null; invite: string; lecteurs: { titre: string; noms: string | null } | null } | null;
  precedente: { titre: string; lien: string } | null;
  suivante: { titre: string; lien: string } | null;
  invite_commentaire: string;
  hub_id: number;
  fil: FilDuRecording;
  v1: { modifier: string | null };
};

export type HistoriquePlaybook = {
  sommaire: Sommaire;
  id: number;
  titre: string;
  lien: string;
  intro: string;
  vide: string;
  versions: {
    auteur: Personne;
    libelle: string;
    titre: { avant: string; apres: string } | null;
    morceaux: { genre: "egal" | "retire" | "ajoute"; texte: string }[];
  }[];
};

export const PLAYBOOK = ["playbook"] as const;
export const playbookPageKey = (id: number) => ["playbook", "page", id] as const;
const valide = (id: number) => Number.isInteger(id) && id > 0;

export function usePlaybook() {
  return useQuery<AccueilPlaybook>({
    queryKey: [...PLAYBOOK, "accueil"],
    queryFn: ({ signal }) => api<{ playbook: AccueilPlaybook }>("/my/playbook", { signal }).then((r) => r.playbook),
  });
}

export function useChapitrePlaybook(id: number) {
  return useQuery<ChapitrePlaybook>({
    queryKey: [...PLAYBOOK, "chapitre", id],
    queryFn: ({ signal }) => api<{ playbook_chapter: ChapitrePlaybook }>(`/my/playbook/chapters/${id}`, { signal }).then((r) => r.playbook_chapter),
    enabled: valide(id),
  });
}

export function usePagePlaybook(id: number) {
  return useQuery<PagePlaybook>({
    queryKey: playbookPageKey(id),
    queryFn: ({ signal }) => api<{ playbook_page: PagePlaybook }>(`/my/playbook/pages/${id}`, { signal }).then((r) => r.playbook_page),
    enabled: valide(id),
  });
}

export function useHistoriquePlaybook(id: number) {
  return useQuery<HistoriquePlaybook>({
    queryKey: [...PLAYBOOK, "historique", id],
    queryFn: ({ signal }) => api<{ playbook_history: HistoriquePlaybook }>(`/my/playbook/pages/${id}/history`, { signal }).then((r) => r.playbook_history),
    enabled: valide(id),
  });
}

// « J'ai lu » : la page revient à jour ; l'accueil (pages clés à lire) se recharge.
export function useJaiLu(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ playbook_page: PagePlaybook; notice: string }>(`/my/playbook/pages/${id}/read`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData(playbookPageKey(id), r.playbook_page);
      void client.invalidateQueries({ queryKey: [...PLAYBOOK, "accueil"] });
    },
  });
}
