import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";

// « Pour toi », tous hubs fusionnés (app/models/notifications_personnelles.rb).

export type LigneNotif = {
  ids: number[];
  kind: string;
  phrase: string;
  complement: string | null;
  acteurs: string[];
  acteurs_total: number;
  title: string | null;
  recording_id: number | null;
  /** A conversation of the Mail space, for what speaks of an email. */
  mail_conversation_id?: number | null;
  mail_review_id?: number | null;
  project: string | null;
  hub_id: number | null;
  created_at: string;
  count: number;
};

export type PourToi = { hubs: { id: number; name: string }[]; a_toi: LigneNotif[]; du_nouveau: LigneNotif[] };

const base = ["my-notifications"] as const;

export function usePourToi(enabled = true) {
  return useQuery<PourToi>({
    queryKey: base,
    enabled,
    queryFn: ({ signal }) => api<{ my_notifications: PourToi }>("/my/notifications", { signal }).then((r) => r.my_notifications),
  });
}

// Marquer lu : des lignes précises (`ids`), ou tout « Du nouveau » (sans ids).
// `keepalive` quand on quitte la page en même temps (ouvrir une ligne).
export function marquerLu(ids?: number[], keepalive = false) {
  return api<{ marked_read: number }>("/my/notifications/read", { method: "POST", body: ids ? { ids } : {}, keepalive });
}

export function useMarquerLu() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (ids: number[] | undefined) => marquerLu(ids),
    onSettled: () =>
      Promise.all([client.invalidateQueries({ queryKey: base }), client.invalidateQueries({ queryKey: homeQueryKey })]),
  });
}

// L'historique du hub courant (v1 `notifications#index`) : `nouveautes` (non
// lues) et `precedentes` (lues), 100 lignes au plus chacune, une par
// notification. `groupe` est la clé du projet (« none » sans projet), celle que
// « Tout marquer lu » d'un groupe renvoie au serveur.
// `indice` : le petit texte sous la ligne (cause d'un échec de transcription, appel
// aux points, note d'une demande) ; `brief` : le rappel J-5 d'une réunion, avec le
// lien vers son ordre du jour.
export type LigneHistorique = LigneNotif & {
  id: number;
  lue: boolean;
  groupe: string;
  arretable: boolean;
  indice?: string | null;
  brief?: { phrase: string; url: string } | null;
};
export type HistoriqueNotifications = { hub: { id: number; name: string }; nouveautes: LigneHistorique[]; precedentes: LigneHistorique[] };

const HISTORIQUE = ["my-notifications-history"] as const;

export function useHistoriqueNotifications() {
  return useQuery<HistoriqueNotifications>({
    queryKey: HISTORIQUE,
    queryFn: ({ signal }) => api<{ notifications_history: HistoriqueNotifications }>("/my/notifications/history", { signal }).then((r) => r.notifications_history),
  });
}

export type GesteHistorique =
  | { geste: "lue"; id: number }
  | { geste: "non_lue"; id: number }
  | { geste: "tout"; groupe?: string }
  | { geste: "arreter"; recording_id: number };

// Les gestes de la v1 : marquer lue / non lue, « Tout marquer lu » (du hub, ou d'un
// projet), « Arrêter les notifications » d'un fil. Les mêmes routes que l'API
// des jetons (`/notifications/:id/read`, `/read_all`, `/recordings/:id/subscription`).
export function useGesteHistorique() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (g: GesteHistorique) => {
      switch (g.geste) {
        case "lue":
          return api(`/notifications/${g.id}/read`, { method: "POST", body: {} });
        case "non_lue":
          return api(`/notifications/${g.id}/read`, { method: "POST", body: { read: "0" } });
        case "tout":
          return api("/notifications/read_all", { method: "POST", body: g.groupe ? { group: g.groupe } : {} });
        case "arreter":
          return api(`/recordings/${g.recording_id}/subscription`, { method: "DELETE" });
      }
    },
    onSettled: () =>
      Promise.all([
        client.invalidateQueries({ queryKey: HISTORIQUE }),
        client.invalidateQueries({ queryKey: base }),
        client.invalidateQueries({ queryKey: homeQueryKey }),
      ]),
  });
}
