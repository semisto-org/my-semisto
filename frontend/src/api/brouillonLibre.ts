import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Un brouillon à lui seul (« Nouveau brouillon » de la v1 : titre et texte, sans
// destination), écrit et repris par GET|POST|PATCH /drafts. Le texte garde ses
// fichiers joints. Le hub de la ligne voyage en X-Hub-Id.

export type BrouillonComplet = {
  id: number;
  kind: "message" | "document";
  title: string | null;
  body: string;
  publish_at: string | null;
  scheduled: boolean;
  updated_at: string | null;
  time_zone: string;
  // Le hub du brouillon : la page le prend d'ici, jamais d'un « hub par défaut ».
  hub_id: number;
  // Faux quand l'éditeur de l'app ne sait pas relire le corps : l'écran le montre en lecture.
  editable_here: boolean;
  destination: { id: number; title: string; project_id: number; project: string } | null;
};

const cle = (id: number, hubId: number | null) => ["brouillon-libre", id, hubId] as const;

// `pret` : le hub est connu (`?hub=` de l'adresse, ou la ligne du brouillon dans
// « Mes brouillons ») ; on ne lit jamais un brouillon dans un hub deviné.
export function useBrouillonComplet(id: number | null, hubId: number | null, pret = true) {
  return useQuery({
    queryKey: cle(id ?? 0, hubId),
    enabled: id !== null && id > 0 && pret,
    retry: false,
    queryFn: ({ signal }) => api<{ draft: BrouillonComplet }>(`/drafts/${id}`, { signal, hubId }).then((r) => r.draft),
  });
}

type Saisie = { id: number | null; hubId: number; title: string; body: string };

// Créer (sans destination) ou corriger : le corps part tel que l'éditeur le rend.
export function useEnregistrerBrouillon() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, hubId, title, body }: Saisie) =>
      id === null
        ? api<{ draft: { id: number } }>("/drafts", { method: "POST", hubId, body: { title, body } })
        : api<{ draft: { id: number } }>(`/drafts/${id}`, { method: "PATCH", hubId, body: { title, body } }),
    onSuccess: () =>
      Promise.all(["mes-brouillons", "brouillon-libre", "brouillons"].map((queryKey) => client.invalidateQueries({ queryKey: [queryKey] }))),
  });
}
