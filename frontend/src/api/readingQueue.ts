import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useEffect, useState } from "react";
import { consommateur } from "../lib/cable";
import { api } from "./client";

// GET /api/v1/my/reading-queue : le bloc « À lire » de l'accueil des projets, dans UN hub
// (X-Hub-Id), tel que la v1 le diffusait en Turbo (app/models/reading_queue.rb).

export type ConversationALire = {
  id: number;
  nom: string;
  groupe: boolean;
  participants: { id: number; name: string }[];
  couverture: string | null;
  non_lus: number;
  auteur: string | null;
  extrait: string | null;
  at: string;
};
export type SalonALire = {
  id: number; // l'id du RECORDING du salon, celui de la Messagerie
  projet: { id: number; name: string };
  non_lus: number;
  auteur: string | null;
  extrait: string | null;
  at: string;
};
export type FileALire = {
  hub: { id: number; name: string } | null;
  total: number;
  conversations: ConversationALire[];
  conversations_autres: number;
  salons: SalonALire[];
  salons_autres: number;
};

const cle = (hubId: number) => ["a-lire", hubId] as const;
// Sans temps réel, la file se relit toutes les 30 s (TanStack Query s'arrête seul sur un onglet caché).
const RELEVE = 30_000;

// Le temps réel : le signal « colonne » de `MessagerieChannel` (le même que celui qui fait bouger la
// boule de l'en-tête et les points de la Messagerie) dit que le non-lu a changé ; la file se relit alors
// avec les droits de la personne. Tant que l'abonnement est confirmé, plus de relevé périodique ; il
// repart si la websocket tombe ou si le serveur refuse l'abonnement.
export function useALire(hubId: number) {
  const client = useQueryClient();
  const [enDirect, setEnDirect] = useState(false);
  useEffect(() => {
    const c = consommateur();
    if (!c) return;
    const abonnement = c.abonner(
      { channel: "MessagerieChannel", hub_id: hubId },
      {
        connecte: () => {
          setEnDirect(true);
          void client.invalidateQueries({ queryKey: cle(hubId) });
        },
        deconnecte: () => setEnDirect(false),
        refuse: () => setEnDirect(false),
        recu: (donnees) => {
          if ((donnees as { type?: string }).type !== "colonne") return;
          void client.invalidateQueries({
            queryKey: cle(hubId),
            refetchType: document.visibilityState === "hidden" ? "none" : "active",
          });
        },
      },
    );
    return () => {
      abonnement.fermer();
      setEnDirect(false);
    };
  }, [client, hubId]);

  return useQuery<FileALire | null>({
    queryKey: cle(hubId),
    queryFn: ({ signal }) => api<{ reading_queue?: FileALire }>("/my/reading-queue", { signal, hubId }).then((r) => r.reading_queue ?? null),
    refetchInterval: enDirect ? false : RELEVE,
  });
}
