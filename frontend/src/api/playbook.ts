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
// `description_html` sont rendus et assainis côté serveur, puis repassés par
// `htmlPlaybook` avant d'être injectés. Écrire (chapitres, co-auteurs, pages,
// ordre, corbeille) passe par app/controllers/api/v1/my_playbook_edition_controller.rb.

export type Statut = { cle: "draft" | "review" | "published"; libelle: string };
export type Personne = { id: number; nom: string; avatar_url: string | null };
export type LienPage = { id: number; titre: string; lien: string };

export type Sommaire = {
  chapitres: { id: number; titre: string; lien: string; pages: (LienPage & { statut: Statut | null })[] }[];
  gestion: boolean;
};

export type AccueilPlaybook = {
  sommaire: Sommaire;
  a_lire: LienPage[];
  a_lire_titre: string | null;
  // Admin du hub : nouveau chapitre, corbeille.
  gestion: boolean;
};

export type ChapitrePlaybook = {
  sommaire: Sommaire;
  id: number;
  titre: string;
  description_html: string | null;
  coauteurs: Personne[];
  pages: (LienPage & { statut: Statut | null; cle: boolean; auteurs: string })[];
  // ecrire : nouvelle page et ordre des pages (admin ou co-auteur) ; modifier : le chapitre (admin).
  gestes: { ecrire: boolean; modifier: boolean };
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
  // Commenter et suivre écrivent dans le QG : faux pour qui le lit sans pouvoir y écrire.
  fil_ouvert: boolean;
  gestes: { modifier: boolean };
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

// Écrire

export type TexteRiche = { editable: boolean; source_html: string | null };
export type Membre = { id: number; nom: string };
export type StatutPossible = { cle: Statut["cle"]; libelle: string };

export type EditionChapitre = {
  id: number;
  titre: string;
  lien: string;
  description: TexteRiche;
  // Le formulaire v1, quand la présentation porte des pièces jointes.
  v1: string | null;
  coauteurs: Membre[];
  candidats: Membre[];
  rang: { position: number; total: number };
};

export type NouvellePage = {
  chapitre: { id: number; titre: string; lien: string };
  statuts: StatutPossible[];
  membres: Membre[];
  auteurs: number[];
};

export type EditionPage = {
  id: number;
  titre: string;
  lien: string;
  chapitre: { id: number; titre: string; lien: string };
  corps: TexteRiche;
  v1: string | null;
  statut: Statut["cle"];
  page_cle: boolean;
  revision_le: string | null;
  auteurs: number[];
  statuts: StatutPossible[];
  membres: Membre[];
};

export type Corbeille = {
  intro: string;
  vide: string;
  elements: { id: number; titre: string; genre: string; chapitre: string | null; supprime_le: string }[];
};

export type PageAEcrire = { title: string; body?: string; status: Statut["cle"]; key_page: boolean; review_on: string | null; author_ids: number[] };
export type Sens = "up" | "down";

const editionChapitreKey = (id: number) => ["playbook", "edition-chapitre", id] as const;
const CORBEILLE = ["playbook", "corbeille"] as const;

// Après une écriture, tout le Playbook se relit (sommaire, chapitres, pages).
function useRelire() {
  const client = useQueryClient();
  return () => client.invalidateQueries({ queryKey: PLAYBOOK });
}

export function useEditionChapitre(id: number) {
  return useQuery<EditionChapitre>({
    queryKey: editionChapitreKey(id),
    queryFn: ({ signal }) => api<{ playbook_chapter_edit: EditionChapitre }>(`/my/playbook/chapters/${id}/edit`, { signal }).then((r) => r.playbook_chapter_edit),
    enabled: valide(id),
  });
}

export function useCreerChapitre() {
  const relire = useRelire();
  return useMutation({
    mutationFn: (c: { title: string; description: string }) =>
      api<{ playbook_chapter: ChapitrePlaybook; notice: string }>("/my/playbook/chapters", { method: "POST", body: c }),
    onSuccess: () => void relire(),
  });
}

export function useModifierChapitre(id: number) {
  const relire = useRelire();
  return useMutation({
    mutationFn: (c: { title: string; description?: string }) =>
      api<{ playbook_chapter: ChapitrePlaybook; notice: string }>(`/my/playbook/chapters/${id}`, { method: "PATCH", body: c }),
    onSuccess: () => void relire(),
  });
}

// Ordre, co-auteurs : le formulaire revient à jour, le reste se relit.
function useGesteDuChapitre<V>(id: number, appel: (v: V) => Promise<{ playbook_chapter_edit: EditionChapitre; notice: string }>) {
  const client = useQueryClient();
  const relire = useRelire();
  return useMutation({
    mutationFn: appel,
    onSuccess: (r) => {
      client.setQueryData(editionChapitreKey(id), r.playbook_chapter_edit);
      void relire();
    },
  });
}

export const useDeplacerChapitre = (id: number) =>
  useGesteDuChapitre(id, (sens: Sens) => api(`/my/playbook/chapters/${id}/move`, { method: "PATCH", body: { direction: sens } }));

export const useAjouterCoauteur = (id: number) =>
  useGesteDuChapitre(id, (userId: number) => api(`/my/playbook/chapters/${id}/coauthors`, { method: "POST", body: { user_id: userId } }));

export const useRetirerCoauteur = (id: number) =>
  useGesteDuChapitre(id, (userId: number) => api(`/my/playbook/chapters/${id}/coauthors/${userId}`, { method: "DELETE" }));

// La corbeille : l'élément n'existe plus ensuite ; sa requête est retirée.
function useSupprimer(chemin: string, cle: readonly unknown[]) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ notice: string; lien: string }>(chemin, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: cle });
      void client.invalidateQueries({ queryKey: PLAYBOOK });
    },
  });
}

export const useSupprimerChapitre = (id: number) => useSupprimer(`/my/playbook/chapters/${id}`, [...PLAYBOOK, "chapitre", id]);
export const useSupprimerPage = (id: number) => useSupprimer(`/my/playbook/pages/${id}`, playbookPageKey(id));

export function useNouvellePage(chapitreId: number) {
  return useQuery<NouvellePage>({
    queryKey: ["playbook", "nouvelle-page", chapitreId],
    queryFn: ({ signal }) => api<{ playbook_page_new: NouvellePage }>(`/my/playbook/chapters/${chapitreId}/pages/new`, { signal }).then((r) => r.playbook_page_new),
    enabled: valide(chapitreId),
  });
}

export function useEditionPage(id: number) {
  return useQuery<EditionPage>({
    queryKey: ["playbook", "edition-page", id],
    queryFn: ({ signal }) => api<{ playbook_page_edit: EditionPage }>(`/my/playbook/pages/${id}/edit`, { signal }).then((r) => r.playbook_page_edit),
    enabled: valide(id),
    // Le formulaire part de la page telle qu'elle était à l'ouverture.
    staleTime: Infinity,
  });
}

export function useCreerPage(chapitreId: number) {
  const relire = useRelire();
  return useMutation({
    mutationFn: (p: PageAEcrire) => api<{ lien: string; notice: string }>(`/my/playbook/chapters/${chapitreId}/pages`, { method: "POST", body: p }),
    onSuccess: () => void relire(),
  });
}

export function useModifierPage(id: number) {
  const relire = useRelire();
  return useMutation({
    mutationFn: (p: PageAEcrire) => api<{ lien: string; notice: string }>(`/my/playbook/pages/${id}`, { method: "PATCH", body: p }),
    onSuccess: () => void relire(),
  });
}

// Monter ou descendre une page : le chapitre revient à jour.
export function useDeplacerPage(chapitreId: number) {
  const client = useQueryClient();
  const relire = useRelire();
  return useMutation({
    mutationFn: (v: { id: number; sens: Sens }) =>
      api<{ playbook_chapter: ChapitrePlaybook; notice: string }>(`/my/playbook/pages/${v.id}/move`, { method: "PATCH", body: { direction: v.sens } }),
    onSuccess: (r) => {
      client.setQueryData([...PLAYBOOK, "chapitre", chapitreId], r.playbook_chapter);
      void relire();
    },
  });
}

export function useCorbeille() {
  return useQuery<Corbeille>({
    queryKey: CORBEILLE,
    queryFn: ({ signal }) => api<{ playbook_trash: Corbeille }>("/my/playbook/trash", { signal }).then((r) => r.playbook_trash),
  });
}

export function useRestaurer() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ playbook_trash: Corbeille; notice: string }>(`/my/playbook/trash/${id}/restore`, { method: "POST" }),
    onSuccess: (r) => {
      client.setQueryData(CORBEILLE, r.playbook_trash);
      void client.invalidateQueries({ queryKey: PLAYBOOK, predicate: (q) => q.queryKey[1] !== "corbeille" });
    },
  });
}
