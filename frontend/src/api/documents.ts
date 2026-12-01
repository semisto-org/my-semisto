import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// L'onglet Documents d'un projet : le coffre « Docs & fichiers » v1, lu par
// les endpoints existants, sans rien de neuf côté serveur.
//   · GET /projects/:id (hub du projet en X-Hub-Id) : ses outils, dont la
//     racine du coffre, et `writable` (la garde d'écriture du modèle) ;
//   · GET /vaults/:id?recursive=true : tout l'arbre en un appel, donc le fil
//     d'Ariane et l'ouverture d'un sous-dossier sans aller-retour ;
//   · GET /vaults/:id : un sous-dossier seul, quand l'arbre revient tronqué.
// Le hub du projet vient de la liste des projets (useMesProjets("tous")).

export type Fichier = { filename: string; content_type: string | null; byte_size: number };

type Commun = {
  id: number;
  title: string;
  bucket_id: number;
  parent_id: number | null;
  created_at: string;
  updated_at: string;
};

export type ElementCoffre = Commun &
  (
    | { recordable_type: "Document" }
    | { recordable_type: "Upload"; file: Fichier | null }
    | { recordable_type: "CloudLink"; cloud_link: { url: string | null; service: string | null } }
  );

export type Dossier = Commun & {
  recordable_type: "Vault";
  // Absents quand l'arbre a été coupé à cette profondeur.
  folders?: Dossier[];
  items?: ElementCoffre[];
};

export type Coffre = { vault: Dossier; truncated: boolean };

export type OutilProjet = { id: number; kind: string; name: string; enabled: boolean; root_recording_id: number | null };

export type FicheProjet = { id: number; name: string; status: string; writable: boolean; tools: OutilProjet[] };

export function useFicheProjet(id: number, hubId: number | null) {
  return useQuery<FicheProjet>({
    queryKey: ["projet", id, hubId],
    queryFn: ({ signal }) => api<{ project: FicheProjet }>(`/projects/${id}`, { signal, hubId }).then((r) => r.project),
    enabled: hubId !== null,
  });
}

export function useCoffre(vaultId: number | null, hubId: number | null) {
  return useQuery<Coffre>({
    queryKey: ["coffre", vaultId, hubId],
    queryFn: ({ signal }) => api<Coffre>(`/vaults/${vaultId}?recursive=true`, { signal, hubId }),
    enabled: vaultId !== null && hubId !== null,
  });
}

export function useDossierSeul(dossierId: number | null, hubId: number | null) {
  return useQuery<Dossier>({
    queryKey: ["coffre-dossier", dossierId, hubId],
    queryFn: ({ signal }) => api<Coffre>(`/vaults/${dossierId}`, { signal, hubId }).then((r) => r.vault),
    enabled: dossierId !== null && hubId !== null,
  });
}
