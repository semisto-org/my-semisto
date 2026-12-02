import { useInfiniteQuery, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La Messagerie, dans un hub (app/controllers/api/v1/my_messaging_controller.rb) :
// GET /my/messaging (la colonne), GET /my/messaging/{channels|pings}/:id (le fil,
// `before` pour l'historique), POST …/messages (écrire), POST …/read (marquer lu).
// Sans `hubId`, le serveur prend le hub de la session, comme l'écran v1.

export type Lieu = "canal" | "direct";
export type Personne = { id: number; name: string };

export type LigneCanal = { lieu: "canal"; id: number; nom: string; projet_id: number; non_lus: number; sourdine: boolean };
export type LigneDirect = {
  lieu: "direct";
  id: number;
  nom: string;
  groupe: boolean;
  participants: Personne[];
  non_lus: number;
  sourdine: boolean;
};
export type Ligne = LigneCanal | LigneDirect;

export type Sommaire = {
  hub: { id: number; name: string };
  non_lus: Ligne[];
  favoris: LigneCanal[];
  qg: { titre: string; canaux: LigneCanal[] } | null;
  sections: { cle: string; titre: string | null; couleur: string | null; canaux: LigneCanal[] }[];
  directs: LigneDirect[];
  aucun_canal: boolean;
  aucun_direct: boolean;
  gardes_a_traiter: number;
  fils_non_lus: number | null;
};

export type Message = {
  id: number;
  corps: string;
  auteur: Personne | null;
  mien: boolean;
  created_at: string;
  reponses: number;
  fil_de: string | null;
  pieces: boolean;
};

export type Conversation = {
  lieu: Lieu;
  id: number;
  nom: string;
  projet: { id: number; name: string } | null;
  archive: boolean;
  lecture_seule: boolean;
  participants?: Personne[];
  v1: string;
};

export type Fenetre = { conversation: Conversation; messages: Message[]; plus_anciens: boolean; frontiere_id: number | null };

// Le temps réel de la v1 passe par des flux Turbo (du HTML) : l'app React relit
// toutes les 10 s, et TanStack Query s'arrête tout seul quand l'onglet est caché.
export const RAFRAICHIR = 10_000;

const chemin = (lieu: Lieu, id: number) => `/my/messaging/${lieu === "canal" ? "channels" : "pings"}/${id}`;
const base = (hubId: number | null) => ["messagerie", hubId ?? "session"] as const;

export function useSommaire(hubId: number | null) {
  return useQuery<Sommaire>({
    queryKey: [...base(hubId), "sommaire"],
    queryFn: ({ signal }) => api<{ messagerie: Sommaire }>("/my/messaging", { signal, hubId }).then((r) => r.messagerie),
    refetchInterval: RAFRAICHIR,
    placeholderData: (precedent) => precedent,
  });
}

// Le premier écran : les derniers messages, relus toutes les 10 s.
export function useFil(hubId: number | null, lieu: Lieu, id: number) {
  return useQuery<Fenetre>({
    queryKey: [...base(hubId), "fil", lieu, id],
    queryFn: ({ signal }) => api<Fenetre>(chemin(lieu, id), { signal, hubId }),
    refetchInterval: RAFRAICHIR,
  });
}

// L'historique, page par page, à partir du plus ancien message du premier écran.
export function useAnciens(hubId: number | null, lieu: Lieu, id: number, ancre: number | null) {
  return useInfiniteQuery({
    queryKey: [...base(hubId), "anciens", lieu, id, ancre],
    queryFn: ({ pageParam, signal }) => api<Fenetre>(`${chemin(lieu, id)}?before=${pageParam}`, { signal, hubId }),
    initialPageParam: ancre ?? 0,
    getNextPageParam: (page) => (page.plus_anciens && page.messages[0] ? page.messages[0].id : undefined),
    enabled: false,
    staleTime: Infinity,
  });
}

export function useMarquerLu(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { lieu: Lieu; id: number }) => api(`${chemin(c.lieu, c.id)}/read`, { method: "POST", hubId }),
    onSettled: () => client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
  });
}

export function useEcrire(hubId: number | null) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (c: { lieu: Lieu; id: number; corps: string }) =>
      api<{ message: Message }>(`${chemin(c.lieu, c.id)}/messages`, { method: "POST", hubId, body: { body: c.corps } }),
    // Rendre la promesse garde l'envoi « en cours » jusqu'au fil rechargé.
    onSettled: (_r, _e, c) =>
      Promise.all([
        client.invalidateQueries({ queryKey: [...base(hubId), "fil", c.lieu, c.id] }),
        client.invalidateQueries({ queryKey: [...base(hubId), "sommaire"] }),
      ]),
  });
}
