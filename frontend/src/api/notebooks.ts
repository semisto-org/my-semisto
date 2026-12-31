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
  title: string;
  authors: string | null;
  online: string;
  description_html: string;
  cover: string | null;
};

export type Proposal = {
  id: number;
  title: string;
  step: string;
  state: string;
  steps: string[] | null;
  reached: number | null;
  word: string | null;
  // Retirer tant que ce n'est pas parti en mise en forme.
  remove: boolean;
  // (R)envoyer son document une fois le sujet validé : le libellé du bouton,
  // l'aide et les types acceptés.
  sending: { button: string; help: string; accept: string } | null;
};

export type MemberHub = { id: number; name: string };

export type NotebooksPage = {
  manage: boolean;
  workshop: number | null;
  open_requests: number;
  hubs: MemberHub[];
  notebooks: NotebookCard[];
  proposals: Proposal[];
};

export type Thanks =
  | { state: "sans_auteur"; account: null }
  | { state: "fait" | "indisponible"; account: string | null; text: string }
  | { state: "sans_portefeuille"; account: string | null; text: string; wallet_card: string }
  | { state: "ouvert"; account: string | null; invitee: string; button: string; confirm: string; help: string };

export type Reader = NotebookCard & { document_url: string; thanks: Thanks };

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
    mutationFn: ({ id, file, progress }: { id: number; file: File; progress?: (f: number) => void }) =>
      sendFile(file, { hubId: null, progress: progress, usage: "notebook_manuscript" }).then((signedId) =>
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
  title: string;
  requested: string;
  description_html: string;
  votes: number;
  vote: boolean;
  remove: boolean;
};

export type Requests = {
  hubs: MemberHub[];
  opened: OpenRequest[];
  done: { id: number; title: string; notebook: { id: number; title: string } | null }[];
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
    mutationFn: (g: { what: "voter" | "retirer_vote" | "retirer"; id: number }) =>
      api<RequestAction>(g.what === "retirer" ? `/my/notebooks/requests/${g.id}` : `/my/notebooks/requests/${g.id}/vote`, {
        method: g.what === "voter" ? "POST" : "DELETE",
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
  title: string;
  step: string;
  state: string;
  propose: string;
  author: { email: string | null; phone: string | null } | null;
  description_html: string;
  manuscrit: { filename: string; byte_size: number; download_url: string; version: string } | null;
  last_word: string | null;
  gestures: WorkshopAction[];
  waiting: string | null;
};

export type Workshop = {
  groups: { review: WorkshopCard[]; design: WorkshopCard[]; author: WorkshopCard[] };
  issues: { id: number; title: string; step: string; state: string; online: boolean }[];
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
    mutationFn: async ({ id, gesture: action, note, pdf, progress }: { id: number; gesture: WorkshopAction; note?: string; pdf?: File; progress?: (f: number) => void }) => {
      const signedId = pdf ? await sendFile(pdf, { hubId: null, progress: progress, usage: "notebook_pdf" }) : undefined;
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
export type NotebookRefusal = { code: string; message: string; fields: Record<string, string> };

export function notebookRefusal(e: unknown, defaultValue = "Le geste n'a pas abouti. Réessaie."): NotebookRefusal {
  if (!(e instanceof ApiError)) return { code: "reseau", message: "Le serveur ne répond pas. Vérifie ta connexion, puis réessaie.", fields: {} };
  const body = (e.details as { error?: { message?: string; fields?: Record<string, string> } }).error ?? {};
  const file: Record<string, string> = {
    too_large: "Le fichier dépasse 100 Mo.",
    upload_failed: "Le fichier n'est pas parti. Vérifie ta connexion, puis réessaie.",
    upload_incomplete: "Le fichier n'est pas arrivé en entier. Réessaie.",
    invalid_signed_id: "Le fichier n'a pas pu être rattaché. Réessaie.",
  };
  return { code: e.code, message: body.message ?? file[e.code] ?? defaultValue, fields: body.fields ?? {} };
}
