import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import type { EnteteSessionApi } from "./academyPresences";
import { api } from "./client";

// L'onglet « Workflow » d'une session Academy (GET /my/academy/sessions/:id/workflow,
// v1 `participant_lists/workflows#show`). Garde de l'outil Formation : membre du
// projet, sans grant `academio`. Les gestes passent par les portes existantes
// /participant_lists/:id/workflow/… (403 `read_only_project` pour qui lit).

export type GestesEcheance = { envoyer: "send" | "retry" | null; decaler: boolean; passer: boolean; retablir: boolean };

export type EcheanceWorkflow = {
  id: number;
  genre: "task" | "email" | "event";
  genre_libelle: string;
  titre: string;
  quand: string;
  echeance: string | null;
  en_retard: boolean;
  statut: string;
  statut_libelle: string;
  detail: string | null;
  decale: string | null;
  remarque: string | null;
  apercu: { sujet: string; corps_html: string } | null;
  tache_id: number | null;
  message_url: string | null;
  gestes: GestesEcheance;
};

export type PageWorkflow = {
  id: number;
  lecture: boolean;
  entete: EnteteSessionApi;
  type: { nom: string; workflow_url: string; sous_titre: string } | null;
  lance_le: string | null;
  publiee_le: string | null;
  etapes: { id: number; moment: string; titre: string; cree: string }[];
  verifications: { cle: string; libelle: string; ok: boolean }[];
  roles: { cle: string; libelle: string; titulaire: string | null; choisi_id: number | null; defaut: string }[];
  personnes: { id: number; nom: string }[];
  phases: { cle: string; libelle: string; echeances: EcheanceWorkflow[] }[];
};

const valide = (id: string | undefined) => !!id && /^\d+$/.test(id);
const cle = (id: string | undefined) => ["academy", "workflow", id] as const;

export function useWorkflow(id: string | undefined) {
  return useQuery({
    queryKey: cle(id),
    queryFn: ({ signal }) =>
      api<{ academy_session_workflow: PageWorkflow }>(`/my/academy/sessions/${encodeURIComponent(id ?? "")}/workflow`, { signal }).then(
        (r) => r.academy_session_workflow,
      ),
    enabled: valide(id),
    retry: false,
  });
}

export type GesteWorkflow =
  | { geste: "start" | "publish" }
  | { geste: "roles"; roles: Record<string, string> }
  | { geste: "deliver" | "skip" | "restore"; run: number }
  | { geste: "shift"; run: number; jours: number };

function appel(listeId: number, g: GesteWorkflow) {
  const base = `/participant_lists/${listeId}/workflow`;
  switch (g.geste) {
    case "start":
    case "publish":
      return api(`${base}/${g.geste}`, { method: "POST" });
    case "roles":
      return api(`${base}/roles`, { method: "PATCH", body: { roles: g.roles } });
    case "shift":
      return api(`${base}/runs/${g.run}/shift`, { method: "PATCH", body: { days: g.jours } });
    default:
      return api(`${base}/runs/${g.run}/${g.geste}`, { method: "POST" });
  }
}

// Rendre la relecture garde le geste « en cours » jusqu'à ce que l'onglet soit à
// jour : l'annonce et le focus portent alors sur la ligne relue.
export function useGesteWorkflow(listeId: number, id: string | undefined) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteWorkflow) => appel(listeId, g),
    onSettled: () =>
      Promise.all([client.invalidateQueries({ queryKey: cle(id) }), client.invalidateQueries({ queryKey: ["academy", "session", String(listeId)] })]),
  });
}
