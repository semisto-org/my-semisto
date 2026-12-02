import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// Semisto Experience dans l'Academy : le calendrier des dates ouvertes aux
// formateur·rices (GET /my/academy/experience) et la page d'une date
// (GET /my/academy/experience/:id), réservés à la lentille `academio`. Les
// gestes passent par les routes de la lentille déjà là
// (`/academio/experience_slots`, `/academio/experience_proposals`). Les types
// suivent les entrées OpenAPI.

export type Choix = { id: number; nom: string };

export type EtatDate = "open" | "deadline_passed" | "past" | "closed" | "assigned";

export type DateDuCalendrier = {
  id: number;
  date: string;
  debut: string;
  fin: string;
  etat: EtatDate;
  etat_libelle: string;
  theme: string | null;
  lieu: string | null;
  propositions: number;
  session: { nom: string } | null;
  date_limite: string | null;
  url: string;
};

export type Calendrier = {
  onglets: Onglet[];
  sous_onglets: Onglet[];
  volets: Onglet[];
  annee: number;
  annees: number[];
  types: Choix[];
  lieux: Choix[];
  liens: { types: string };
  deuxiemes_samedis: boolean;
  modele: { date: string | null; debut: string; fin: string; type_id: number | null; lieu_id: number | null };
  dates: DateDuCalendrier[];
};

export type Proposition = {
  id: number;
  titre: string;
  formateur: string;
  adhesion: { cle: string; libelle: string };
  statut: "submitted" | "selected" | "declined" | "withdrawn";
  statut_libelle: string;
  resume: string;
  details: { libelle: string; texte: string }[];
  minimum: number;
  maximum: number;
  prix_cents: number;
  frais_cents: number;
  frais: { libelle: string; montant_cents: number }[];
  remuneration: string;
  facturation_nom: string;
  facturation_numero: string | null;
  contact: string;
  telephone: string | null;
  convention: string;
  minimum_reglable: boolean;
  retenable: boolean;
  declinable: boolean;
};

export type PageDate = {
  date: {
    id: number;
    date: string;
    debut: string;
    fin: string;
    etat: EtatDate;
    etat_libelle: string;
    type_id: number;
    lieu_id: number | null;
    theme: string;
    notes: string;
    date_limite: string | null;
    statut: string;
    fermable: boolean;
  };
  types: Choix[];
  lieux: Choix[];
  session: { nom: string; url: string } | null;
  session_retenue: {
    proposition_id: number;
    titre: string;
    annulee_le: string | null;
    annulable: boolean;
    inscrits: number | null;
    minimum: number;
    sous_minimum: boolean;
  } | null;
  propositions: Proposition[];
  supprimable: boolean;
  liens: { calendrier: string; v1: string };
};

// Ce que le formulaire d'une date écrit (`ExperienceSlot::EDITABLE_ATTRIBUTES`).
export type DateEcrite = {
  date: string;
  start_time: string;
  end_time: string;
  training_type_id: number | null;
  training_location_id: number | null;
  theme: string;
  proposals_deadline: string;
  notes: string;
  status?: "open" | "closed";
};

const CLE = ["academy", "experience"] as const;

export function useCalendrier(annee: number | null, enabled = true) {
  return useQuery({
    queryKey: [...CLE, "calendrier", annee],
    queryFn: () => api<{ academy_experience: Calendrier }>(`/my/academy/experience${annee ? `?year=${annee}` : ""}`).then((r) => r.academy_experience),
    placeholderData: keepPreviousData,
    enabled,
  });
}

export function usePageDate(id: number, enabled = true) {
  return useQuery({
    queryKey: [...CLE, "date", id],
    queryFn: () => api<{ academy_experience_date: PageDate }>(`/my/academy/experience/${id}`).then((r) => r.academy_experience_date),
    enabled,
  });
}

function useEcriture<V, R = unknown>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    // Le calendrier, la date, et l'accueil (une session peut naître).
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

type DateRendue = { experience_slot: { id: number; date: string } };

export const useOuvrirDate = () => useEcriture<DateEcrite, DateRendue>((d) => api("/academio/experience_slots", { method: "POST", body: d }));

export const useDeuxiemesSamedis = () =>
  useEcriture<{ annee: number; modele: Partial<DateEcrite> }, { experience_slots: { id: number }[] }>(({ annee, modele }) =>
    api(`/academio/experience_slots/second_saturdays?year=${annee}`, { method: "POST", body: modele }),
  );

export const useModifierDate = (id: number) => useEcriture<DateEcrite, DateRendue>((d) => api(`/academio/experience_slots/${id}`, { method: "PATCH", body: d }));

export const useSupprimerDate = (id: number) => {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/academio/experience_slots/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: [...CLE, "date", id] });
      return client.invalidateQueries({ queryKey: [...CLE, "calendrier"] });
    },
  });
};

export type GesteProposition = "select" | "decline" | "cancel";

export const useGesteProposition = () =>
  useEcriture<{ id: number; geste: GesteProposition }>(({ id, geste }) => api(`/academio/experience_proposals/${id}/${geste}`, { method: "POST" }));

export const useMinimum = () =>
  useEcriture<{ id: number; minimum: number }>(({ id, minimum }) =>
    api(`/academio/experience_proposals/${id}`, { method: "PATCH", body: { min_participants: minimum } }),
  );

// « 13 mars 2027 », « samedi 13 mars », « mars 2027 », sans fuseau : des jours calendaires.
function jour(iso: string): Date {
  const [y, m, d] = iso.slice(0, 10).split("-").map(Number);
  return new Date(y ?? 1970, (m ?? 1) - 1, d ?? 1);
}
export const jourSemaine = (iso: string) => new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long" }).format(jour(iso));
export const jourComplet = (iso: string) => new Intl.DateTimeFormat("fr-BE", { weekday: "long", day: "numeric", month: "long", year: "numeric" }).format(jour(iso));
export const jourLong = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "long", year: "numeric" }).format(jour(iso));
export const jourCourt = (iso: string) => new Intl.DateTimeFormat("fr-BE", { day: "numeric", month: "short", year: "numeric" }).format(jour(iso));
export const mois = (iso: string) => {
  const t = new Intl.DateTimeFormat("fr-BE", { month: "long", year: "numeric" }).format(jour(iso));
  return t.charAt(0).toUpperCase() + t.slice(1);
};
export const euros = (cents: number) =>
  new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: cents % 100 === 0 ? 0 : 2 }).format(cents / 100);
