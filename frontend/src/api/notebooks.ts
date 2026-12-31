import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api, ApiError } from "./client";
import { sendFile } from "./directUpload";

// GET /api/v1/my/notebooks et /my/notebooks/:id (app/models/member_notebooks.rb) :
// les carnets de l'Espace Membre, pour MA fiche membre, tous hubs (aucun
// X-Hub-Id). Les phrases arrivent écrites, dans les clés `carnets.*` de la v1.
// Le PDF et la couverture sont servis par le portail (/my/notebooks/:id/…).
// Proposer, envoyer son document, les sujets demandés et l'atelier : plus bas.

export type NotebookCard = {
  id: number;
  titre: string;
  auteurs: string | null;
  en_ligne: string;
  description_html: string;
  couverture: string | null;
};

export type Proposal = {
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

export type MemberHub = { id: number; nom: string };

export type NotebooksPage = {
  gerer: boolean;
  atelier: number | null;
  demandes_ouvertes: number;
  hubs: MemberHub[];
  carnets: NotebookCard[];
  propositions: Proposal[];
};

export type Thanks =
  | { etat: "sans_auteur"; compte: null }
  | { etat: "fait" | "indisponible"; compte: string | null; texte: string }
  | { etat: "sans_portefeuille"; compte: string | null; texte: string; portefeuille: string }
  | { etat: "ouvert"; compte: string | null; invite: string; bouton: string; confirmer: string; aide: string };

export type Reader = NotebookCard & { document_url: string; merci: Thanks };

export const notebookKey = ["my-notebooks"];

export function useNotebooks() {
  return useQuery({ queryKey: notebookKey, queryFn: ({ signal }) => api<{ notebooks: NotebooksPage }>("/my/notebooks", { signal }).then((r) => r.notebooks) });
}

export function useNotebook(id: string | undefined) {
  return useQuery({
    queryKey: [...notebookKey, id],
    enabled: !!id,
    // Chaque ouverture compte une lecture : pas de relecture en tâche de fond.
    staleTime: Infinity,
    refetchOnWindowFocus: false,
    queryFn: ({ signal }) => api<{ notebook: Reader }>(`/my/notebooks/${id}`, { signal }).then((r) => r.notebook),
  });
}

export function useThank(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ notebook: Reader; message: string }>(`/my/notebooks/${id}/thank`, { method: "POST" }),
    onSuccess: ({ notebook }) => client.setQueryData([...notebookKey, String(id)], notebook),
  });
}

// ── Proposer un carnet (POST/PATCH/DELETE /my/notebooks/proposals) ──────────
// Chaque geste rend la liste à jour et la phrase de la v1.

type Action = { notebooks: NotebooksPage; message: string };

export function usePropose() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: { hub_id: number | null; title: string; description: string }) =>
      api<Action & { proposal_id: number }>("/my/notebooks/proposals", { method: "POST", body: body }),
    onSuccess: (r) => client.setQueryData(notebookKey, r.notebooks),
  });
}

export function useSendDocument() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, fichier: file, progres: progress }: { id: number; fichier: File; progres?: (f: number) => void }) =>
      sendFile(file, { hubId: null, progres: progress, usage: "notebook_manuscript" }).then((signedId) =>
        api<Action>(`/my/notebooks/proposals/${id}/manuscript`, { method: "PATCH", body: { manuscript: signedId } }),
      ),
    onSuccess: (r) => client.setQueryData(notebookKey, r.notebooks),
  });
}

export function useRemoveProposal() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<Action>(`/my/notebooks/proposals/${id}`, { method: "DELETE" }),
    onSuccess: (r) => client.setQueryData(notebookKey, r.notebooks),
  });
}

// ── Les sujets demandés (GET/POST/DELETE /my/notebooks/requests) ────────────

export type OpenRequest = {
  id: number;
  titre: string;
  demandee: string;
  description_html: string;
  votes: number;
  vote: boolean;
  retirer: boolean;
};

export type Requests = {
  hubs: MemberHub[];
  ouvertes: OpenRequest[];
  realisees: { id: number; titre: string; carnet: { id: number; titre: string } | null }[];
};

export const requestKey = ["my-notebook-requests"];

export function useRequests() {
  return useQuery({
    queryKey: requestKey,
    queryFn: ({ signal }) => api<{ requests: Requests }>("/my/notebooks/requests", { signal }).then((r) => r.requests),
  });
}

type RequestAction = { requests: Requests; message?: string };

export function useRequestAction() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: { quoi: "voter" | "retirer_vote" | "retirer"; id: number }) =>
      api<RequestAction>(g.quoi === "retirer" ? `/my/notebooks/requests/${g.id}` : `/my/notebooks/requests/${g.id}/vote`, {
        method: g.quoi === "voter" ? "POST" : "DELETE",
      }),
    onSuccess: (r) => {
      client.setQueryData(requestKey, r.requests);
      void client.invalidateQueries({ queryKey: notebookKey });
    },
  });
}

export function useRequest() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: { hub_id: number | null; title: string; description: string }) =>
      api<RequestAction & { request_id: number }>("/my/notebooks/requests", { method: "POST", body: body }),
    onSuccess: (r) => {
      client.setQueryData(requestKey, r.requests);
      void client.invalidateQueries({ queryKey: notebookKey });
    },
  });
}

// ── L'atelier (GET /my/notebooks/workshop, PATCH …/workshop/:id/:step) ──────

export type WorkshopAction = "approve_topic" | "approve_manuscript" | "request_changes" | "decline" | "publish";

export type WorkshopCard = {
  id: number;
  titre: string;
  etape: string;
  etat: string;
  propose: string;
  auteur: { email: string | null; telephone: string | null } | null;
  description_html: string;
  manuscrit: { filename: string; byte_size: number; download_url: string; version: string } | null;
  dernier_mot: string | null;
  gestes: WorkshopAction[];
  attente: string | null;
};

export type Workshop = {
  groupes: { review: WorkshopCard[]; design: WorkshopCard[]; author: WorkshopCard[] };
  issues: { id: number; titre: string; etape: string; etat: string; en_ligne: boolean }[];
};

export const workshopKey = ["my-notebook-workshop"];

export function useWorkshop() {
  return useQuery({
    queryKey: workshopKey,
    queryFn: ({ signal }) => api<{ workshop: Workshop }>("/my/notebooks/workshop", { signal }).then((r) => r.workshop),
  });
}

export function useWorkshopAction() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: async ({ id, geste: action, note, pdf, progres: progress }: { id: number; geste: WorkshopAction; note?: string; pdf?: File; progres?: (f: number) => void }) => {
      const signedId = pdf ? await sendFile(pdf, { hubId: null, progres: progress, usage: "notebook_pdf" }) : undefined;
      return api<{ workshop: Workshop; message: string }>(`/my/notebooks/workshop/${id}/${action}`, {
        method: "PATCH",
        body: action === "publish" ? { pdf: signedId } : { note: note ?? "" },
      });
    },
    onSuccess: (r) => {
      client.setQueryData(workshopKey, r.workshop);
      void client.invalidateQueries({ queryKey: notebookKey });
    },
  });
}

// ── Un geste refusé ─────────────────────────────────────────────────────────
// Le serveur dit sa phrase (`message`) et, pour un formulaire, le message de
// chaque champ (`fields`). Un fichier qui n'est pas parti n'a pas de phrase
// serveur : on la dit ici.
export type NotebookRefusal = { code: string; message: string; champs: Record<string, string> };

export function notebookRefusal(e: unknown, defaultValue = "Le geste n'a pas abouti. Réessaie."): NotebookRefusal {
  if (!(e instanceof ApiError)) return { code: "reseau", message: "Le serveur ne répond pas. Vérifie ta connexion, puis réessaie.", champs: {} };
  const body = (e.details as { error?: { message?: string; fields?: Record<string, string> } }).error ?? {};
  const file: Record<string, string> = {
    too_large: "Le fichier dépasse 100 Mo.",
    upload_failed: "Le fichier n'est pas parti. Vérifie ta connexion, puis réessaie.",
    upload_incomplete: "Le fichier n'est pas arrivé en entier. Réessaie.",
    invalid_signed_id: "Le fichier n'a pas pu être rattaché. Réessaie.",
  };
  return { code: e.code, message: body.message ?? file[e.code] ?? defaultValue, champs: body.fields ?? {} };
}
