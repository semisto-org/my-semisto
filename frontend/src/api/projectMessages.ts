import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/projects/:id/messages : l'onglet « Messages » d'un projet,
// résolu dans le hub du projet (app/models/messages_du_projet.rb).

export type CategorieMessage = { id: number | null; label: string };

export type MessageDuTableau = {
  id: number;
  title: string;
  category: CategorieMessage | null;
  auteur: { id: number; name: string } | null;
  created_at: string;
  extrait: string | null;
  commentaires: number;
  epingle: boolean;
  lu: boolean;
};

export type MessagesDuProjet = {
  projet: { id: number; name: string; hub_id: number; archived: boolean; writable: boolean };
  outils: { taches: number | null; documents: number | null };
  tableau: { id: number; title: string } | null;
  categories: { id: number; label: string }[];
  messages: MessageDuTableau[];
};

export function useMessagesDuProjet(id: number) {
  return useQuery<MessagesDuProjet>({
    queryKey: ["project-messages", id],
    queryFn: ({ signal }) =>
      api<{ project_messages: MessagesDuProjet }>(`/my/projects/${id}/messages`, { signal }).then((r) => r.project_messages),
    enabled: Number.isInteger(id) && id > 0,
  });
}
