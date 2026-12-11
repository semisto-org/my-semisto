import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";
import { envoyerFichier } from "./envoiDirect";

// GET /api/v1/my/notebooks et /my/notebooks/:id (app/models/carnets_membre.rb) :
// les carnets de l'Espace Membre, pour MA fiche membre, tous hubs (aucun
// X-Hub-Id). Les phrases arrivent écrites, dans les clés `carnets.*` de la v1.
// Le PDF et la couverture sont servis par le portail (/my/notebooks/:id/…).
// Proposer, envoyer son document, les sujets demandés et l'atelier : plus bas.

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
  // Retirer tant que ce n'est pas parti en mise en forme.
  retirer: boolean;
  // (R)envoyer son document une fois le sujet validé : le libellé du bouton,
  // l'aide et les types acceptés.
  envoi: { bouton: string; aide: string; accept: string } | null;
};

export type HubDuMembre = { id: number; nom: string };

export type Carnets = {
  gerer: boolean;
  atelier: number | null;
  demandes_ouvertes: number;
  hubs: HubDuMembre[];
  carnets: CarteCarnet[];
  propositions: Proposition[];
};

export type Merci =
  | { etat: "sans_auteur"; compte: null }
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

// ── Proposer un carnet (POST/PATCH/DELETE /my/notebooks/proposals) ──────────
// Chaque geste rend la liste à jour et la phrase de la v1.

type Geste = { notebooks: Carnets; message: string };

export function useProposer() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: { hub_id: number | null; title: string; description: string }) =>
      api<Geste & { proposal_id: number }>("/my/notebooks/proposals", { method: "POST", body: corps }),
    onSuccess: (r) => client.setQueryData(cleCarnets, r.notebooks),
  });
}

export function useEnvoyerDocument() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, fichier, progres }: { id: number; fichier: File; progres?: (f: number) => void }) =>
      envoyerFichier(fichier, { hubId: null, progres, usage: "notebook_manuscript" }).then((signedId) =>
        api<Geste>(`/my/notebooks/proposals/${id}/manuscript`, { method: "PATCH", body: { manuscript: signedId } }),
      ),
    onSuccess: (r) => client.setQueryData(cleCarnets, r.notebooks),
  });
}

export function useRetirerProposition() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<Geste>(`/my/notebooks/proposals/${id}`, { method: "DELETE" }),
    onSuccess: (r) => client.setQueryData(cleCarnets, r.notebooks),
  });
}

// ── Les sujets demandés (GET/POST/DELETE /my/notebooks/requests) ────────────

export type DemandeOuverte = {
  id: number;
  titre: string;
  demandee: string;
  description_html: string;
  votes: number;
  vote: boolean;
  retirer: boolean;
};

export type Demandes = {
  hubs: HubDuMembre[];
  ouvertes: DemandeOuverte[];
  realisees: { id: number; titre: string; carnet: { id: number; titre: string } | null }[];
};

export const cleDemandes = ["my-notebook-requests"];

export function useDemandes() {
  return useQuery({
    queryKey: cleDemandes,
    queryFn: ({ signal }) => api<{ requests: Demandes }>("/my/notebooks/requests", { signal }).then((r) => r.requests),
  });
}

type GesteDemande = { requests: Demandes; message?: string };

export function useGesteDemande() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: { quoi: "voter" | "retirer_vote" | "retirer"; id: number }) =>
      api<GesteDemande>(g.quoi === "retirer" ? `/my/notebooks/requests/${g.id}` : `/my/notebooks/requests/${g.id}/vote`, {
        method: g.quoi === "voter" ? "POST" : "DELETE",
      }),
    onSuccess: (r) => {
      client.setQueryData(cleDemandes, r.requests);
      void client.invalidateQueries({ queryKey: cleCarnets });
    },
  });
}

export function useDemander() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (corps: { hub_id: number | null; title: string; description: string }) =>
      api<GesteDemande & { request_id: number }>("/my/notebooks/requests", { method: "POST", body: corps }),
    onSuccess: (r) => {
      client.setQueryData(cleDemandes, r.requests);
      void client.invalidateQueries({ queryKey: cleCarnets });
    },
  });
}

// ── L'atelier (GET /my/notebooks/workshop, PATCH …/workshop/:id/:step) ──────

export type GesteAtelier = "approve_topic" | "approve_manuscript" | "request_changes" | "decline" | "publish";

export type CarteAtelier = {
  id: number;
  titre: string;
  etape: string;
  etat: string;
  propose: string;
  auteur: { email: string | null; telephone: string | null } | null;
  description_html: string;
  manuscrit: { filename: string; byte_size: number; download_url: string; version: string } | null;
  dernier_mot: string | null;
  gestes: GesteAtelier[];
  attente: string | null;
};

export type Atelier = {
  groupes: { review: CarteAtelier[]; design: CarteAtelier[]; author: CarteAtelier[] };
  issues: { id: number; titre: string; etape: string; etat: string; en_ligne: boolean }[];
};

export const cleAtelier = ["my-notebook-workshop"];

export function useAtelier() {
  return useQuery({
    queryKey: cleAtelier,
    queryFn: ({ signal }) => api<{ workshop: Atelier }>("/my/notebooks/workshop", { signal }).then((r) => r.workshop),
  });
}

export function useGesteAtelier() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, geste, note, pdf, progres }: { id: number; geste: GesteAtelier; note?: string; pdf?: File; progres?: (f: number) => void }) => {
      const signedId = pdf ? await envoyerFichier(pdf, { hubId: null, progres, usage: "notebook_pdf" }) : undefined;
      return api<{ workshop: Atelier; message: string }>(`/my/notebooks/workshop/${id}/${geste}`, {
        method: "PATCH",
        body: geste === "publish" ? { pdf: signedId } : { note: note ?? "" },
      });
    },
    onSuccess: (r) => {
      client.setQueryData(cleAtelier, r.workshop);
      void client.invalidateQueries({ queryKey: cleCarnets });
    },
  });
}

// ── Un geste refusé ─────────────────────────────────────────────────────────
// Le serveur dit sa phrase (`message`) et, pour un formulaire, le message de
// chaque champ (`fields`). Un fichier qui n'est pas parti n'a pas de phrase
// serveur : on la dit ici.
export type RefusCarnet = { code: string; message: string; champs: Record<string, string> };

export function refusCarnet(e: unknown, defaut = "Le geste n'a pas abouti. Réessaie."): RefusCarnet {
  if (!(e instanceof ApiError)) return { code: "reseau", message: "Le serveur ne répond pas. Vérifie ta connexion, puis réessaie.", champs: {} };
  const corps = (e.details as { error?: { message?: string; fields?: Record<string, string> } }).error ?? {};
  const fichier: Record<string, string> = {
    too_large: "Le fichier dépasse 100 Mo.",
    upload_failed: "Le fichier n'est pas parti. Vérifie ta connexion, puis réessaie.",
    upload_incomplete: "Le fichier n'est pas arrivé en entier. Réessaie.",
    invalid_signed_id: "Le fichier n'a pas pu être rattaché. Réessaie.",
  };
  return { code: e.code, message: corps.message ?? fichier[e.code] ?? defaut, champs: corps.fields ?? {} };
}
