import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";
import { FUSEAU } from "../lib/dates";

// Les fils relais de Semisto Experience vus par la coordination : la liste
// (GET /my/academy/experience/messages), un fil (…/messages/:id) et la réponse
// à l'inscrit à la place du formateur (POST …/messages/:id/reponses),
// réservés à la lentille `academio`. Les types suivent les entrées OpenAPI.

type Volets = { onglets: Onglet[]; sous_onglets: Onglet[]; volets: Onglet[] };

type EnteteFil = { id: number; inscrit: string; session: string; formateur: string | null };

export type LigneFil = EnteteFil & {
  extrait: string;
  a_repondre: boolean;
  messages: number;
  messages_libelle: string;
  dernier_le: string;
  url: string;
};

export type PageFils = Volets & { fils: LigneFil[] };

export type MessageRelais = {
  id: number;
  sens: "to_trainer" | "to_participant";
  de: string;
  coordination: boolean;
  objet: string | null;
  corps: string;
  pieces_jointes: string | null;
  le: string;
};

export type PageFil = Volets & {
  fil: EnteteFil;
  messages: MessageRelais[];
  reponse: { possible: boolean; refus: string | null };
  liens: { fils: string };
};

const CLE = ["academy", "experience", "messages"] as const;

export function usePageFils(enabled = true) {
  return useQuery({
    queryKey: [...CLE],
    queryFn: () => api<{ academy_experience_messages: PageFils }>("/my/academy/experience/messages").then((r) => r.academy_experience_messages),
    enabled,
  });
}

export function usePageFil(id: number, enabled = true) {
  return useQuery({
    queryKey: [...CLE, id],
    queryFn: () => api<{ academy_experience_fil: PageFil }>(`/my/academy/experience/messages/${id}`).then((r) => r.academy_experience_fil),
    enabled,
  });
}

export function useRepondre(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (v: { subject: string; body: string }) =>
      api<{ experience_message: { id: number }; annonce: string }>(`/my/academy/experience/messages/${id}/reponses`, { method: "POST", body: v }),
    onSuccess: () => client.invalidateQueries({ queryKey: [...CLE] }),
  });
}

// « 8 oct. 2026 à 10:05 », à Bruxelles.
export function dateEtHeure(iso: string): string {
  const d = new Date(iso);
  const jour = new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric", timeZone: FUSEAU }).format(d);
  const heure = new Intl.DateTimeFormat("fr-BE", { hour: "2-digit", minute: "2-digit", timeZone: FUSEAU }).format(d);
  return `${jour} à ${heure}`;
}
