import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/agenda, tous hubs fusionnés (app/models/agenda_personnel.rb).

export type Evenement = {
  id: number;
  title: string;
  starts_at: string;
  ends_at: string | null;
  all_day: boolean;
  location: string | null;
  cancelled: boolean;
  project: string;
  project_id: number;
  archived: boolean;
  hub_id: number;
  pole: string;
  organizers: string[];
  participants: number;
  // Organizers and participants, without duplicates (#381): the « +N » of the avatars.
  people_count: number;
  mine: boolean;
  organizes: boolean;
  openable: boolean;
  website_url: string | null;
  // L'événement a lieu en ce moment (v1 `ScheduleEntry#ongoing?`).
  en_cours: boolean;
  // Marked over before its planned end.
  ended?: boolean;
  // The meeting's video link, only while it can be joined and for an event the reader may open.
  video_url?: string | null;
};

// Une entrée de « À venir » : l'événement, et le jour sous lequel il s'annonce (un événement
// commencé hier et encore en cours s'annonce aujourd'hui).
export type EvenementAVenir = Evenement & { jour: string };
export type AVenir = { cette_semaine: EvenementAVenir[]; semaine_prochaine: EvenementAVenir[]; plus_tard: EvenementAVenir[] };

// Une tâche datée (couche optionnelle), d'un projet actif où j'ai un rôle.
export type TacheDatee = { id: number; title: string; due_on: string; project: string; project_id: number; hub_id: number; pole: string };

// Le flux iCal d'un hub, sous les filtres de l'écran. `poles` : clé de pastille -> identifiant du pôle chez ce hub.
export type Abonnement = { hub_id: number; hub: string; url: string; poles: Record<string, string> };

export type Affiche = "events" | "tasks" | "events_tasks";

export type PoleLegende = { key: string; label: string; color: string };
export type Conge = { hub_id: number; du: string; au: string; label: string | null };
export type Anniversaire = { date: string; name: string };

export type Agenda = {
  debut: string;
  fin: string;
  scope: "tout" | "moi";
  show: Affiche;
  date: string;
  personne_id: number | null;
  q: string | null;
  favoris: boolean;
  hubs: { id: number; name: string }[];
  poles: PoleLegende[];
  evenements: Evenement[];
  taches: TacheDatee[];
  conges: Conge[];
  anniversaires: Anniversaire[];
  // Les événements de la période sans aucun filtre serveur : `total - evenements.length` est ce que la vue cache.
  total: number;
  a_venir: AVenir;
  abonnements: Abonnement[];
};

// Les filtres de la requête (adresse de l'écran et paramètres de l'API).
export type FiltresAgenda = {
  scope: "tout" | "moi";
  show: Affiche | null;
  personne: string | null;
  q: string | null;
  projets: number[];
  favoris: boolean;
};

export const SANS_FILTRE: FiltresAgenda = { scope: "tout", show: null, personne: null, q: null, projets: [], favoris: false };

export type ProjetFiltre = { id: number; name: string; hub_id: number; pole: string; archived: boolean; favori: boolean };
export type FiltresChoix = { personnes: { id: number; name: string }[]; projets: ProjetFiltre[] };

export function useAgenda(debut: string, fin: string, f: FiltresAgenda) {
  // L'ordre des trois premiers paramètres ne bouge pas ; les filtres s'ajoutent à la suite.
  const requete = new URLSearchParams({ debut, fin, scope: f.scope });
  if (f.show) requete.set("show", f.show);
  if (f.personne) requete.set("person_id", f.personne);
  if (f.q) requete.set("q", f.q);
  for (const id of f.projets) requete.append("project_ids[]", String(id));
  if (f.favoris) requete.set("starred", "1");
  const adresse = requete.toString().replace(/%5B%5D/g, "[]");
  return useQuery<Agenda>({
    queryKey: ["agenda", adresse],
    queryFn: ({ signal }) => api<{ agenda: Agenda }>(`/agenda?${adresse}`, { signal }).then((r) => r.agenda),
    // En changeant de semaine, l'ancienne reste affichée le temps que la suivante arrive.
    placeholderData: (precedent: Agenda | undefined) => precedent,
  });
}

// Les personnes de mes hubs et les projets que je lis : de quoi choisir un filtre.
export function useFiltresAgenda() {
  return useQuery<FiltresChoix>({
    queryKey: ["agenda", "filtres"],
    queryFn: ({ signal }) => api<{ filtres: FiltresChoix }>("/agenda/filtres", { signal }).then((r) => r.filtres),
    staleTime: 5 * 60_000,
  });
}
