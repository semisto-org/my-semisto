import { keepPreviousData, useQuery } from "@tanstack/react-query";
import type { CommentMenuData } from "../components/CommentCard";
import { api } from "./client";
import type { NoteVocale } from "./messagerie";

// « Tout » (v2), d'après la v1 « La totale » (/everything) : le lanceur à
// quatre écrans, et le contenu d'un écran (50 éléments au plus, du hub
// courant, filtrables par personne). GET /my/everything et /my/everything/{screen}.

export type EverythingKey = "messages" | "files" | "tasks" | "comments";
export type EverythingScreenInfo = { key: EverythingKey; title: string; subtitle: string };
export type EverythingLink = { app: string } | { v1: string };
export type EverythingItem = {
  id: number;
  type: string;
  type_label: string;
  title: string | null;
  project: { id: number; name: string | null };
  holder: string | null;
  creator: { id: number; name: string | null };
  created_at: string;
  completed: boolean | null;
  excerpt: string | null;
  lien: EverythingLink;
  // Une tâche ou une carte.
  assignees?: { id: number; name: string | null }[];
  due_on?: string | null;
  subtasks?: { total: number; done: number } | null;
  // Une tâche, une carte ou un message.
  comments_count?: number;
  // Un message.
  category?: string | null;
  // Un commentaire : tout ce que lit sa carte (corps, réactions, droits du menu •••).
  commentaire?: CommentaireDeTout;
  // Un fichier, un document ou un lien.
  fichier?: FichierDeTout;
};
export type CommentaireDeTout = CommentMenuData & {
  auteur: { id: number | null; name: string | null } | null;
  created_at: string;
  nature: "internal" | "reply" | "inbound";
  note_vocale: NoteVocale | null;
  source_html: string | null;
  // Les fichiers d'une réponse reçue par e-mail.
  pieces: { nom: string; taille: number; type: string; url: string }[];
};
export type FichierDeTout = {
  genre: "upload" | "document" | "lien";
  peut_ecrire: boolean;
  // Un fichier envoyé (les champs suivants manquent s'il est sans pièce).
  legende?: string | null;
  nom?: string;
  type?: string;
  taille?: number;
  apercu?: "image" | "pdf" | null;
  vignette?: string | null;
  url_apercu?: string | null;
  url_telechargement?: string;
  // Un lien : son adresse et son service.
  adresse?: string;
  service?: string | null;
};
export type EverythingScreen = EverythingScreenInfo & {
  limit: number;
  person_id: number | null;
  // Le hub des gestes (réagir, corriger, jeter) : la spine se lit dans ce hub.
  hub_id: number;
  people: { id: number; name: string }[];
  items: EverythingItem[];
};

export const EVERYTHING_KEYS: EverythingKey[] = ["messages", "files", "tasks", "comments"];

export const useEverything = () =>
  useQuery({
    queryKey: ["my", "everything"],
    queryFn: ({ signal }) => api<{ everything: { screens: EverythingScreenInfo[] } }>("/my/everything", { signal }).then((r) => r.everything.screens),
  });

export const useEverythingScreen = (key: EverythingKey, personId: string) =>
  useQuery<EverythingScreen>({
    queryKey: ["my", "everything", key, personId],
    queryFn: ({ signal }) =>
      api<{ everything_screen: EverythingScreen }>(`/my/everything/${key}${personId ? `?person_id=${encodeURIComponent(personId)}` : ""}`, { signal }).then(
        (r) => r.everything_screen,
      ),
    // Changer de personne garde la liste précédente à l'écran le temps de la relecture.
    placeholderData: keepPreviousData,
  });
