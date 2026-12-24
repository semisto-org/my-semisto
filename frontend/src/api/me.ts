import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

export type Hub = { id: number; name: string; role: string; default: boolean };

export type Me = {
  id: number;
  name: string;
  first_name: string | null;
  last_name: string | null;
  email: string;
  kind: string;
  // « team » (défaut : session d'équipe) ou « member_only » : une session du portail
  // My Semisto, sans compte d'équipe. L'app n'y montre que l'espace membre ; la
  // frontière, elle, est au serveur (403 `member_session_only`).
  session_kind?: "team" | "member_only";
  // Une prise d'identité du portail : lecture seule, on la quitte en se déconnectant.
  portal_impersonation?: boolean;
  // Nul pour une session du portail sans adhésion à un hub (porteur de jardin).
  current_hub: { id: number; name: string } | null;
  hubs: Hub[];
  grants: string[];
  // Une porte sur l'Espace Membre (l'interrupteur « Membre / Hub » de la v1).
  espace_membre: boolean;
  // Membre de l'association : les entrées « Annuaire » et « Marketplace » du menu.
  asbl_member?: boolean;
  // Cotisation payée (ou offerte) aujourd'hui : l'entrée « Pépinière » du menu.
  membership_in_order?: boolean;
  // Membre actif du hub courant : les entrées Agenda, Projets, Bibliothèque, Tâches, Playbook et Outils du menu.
  active_member?: boolean;
  // L'entrée « Espace formateur » (v1 `academy_trainer_only`) : j'anime une activité Academy.
  espace_formateur?: boolean;
  // L'entrée « Semisto Experience » (v1 `trainer_only`) : formateur·rice Experience invité·e.
  espace_experience?: boolean;
  // Superadmin : portes réseau / prise d'identité (Adminland), pas la rail.
  superadmin?: boolean;
  // L'entrée « Rapports » (aperçu du menu v1, comptes de préversion).
  apercu_rapports?: boolean;
  // ISC-239 : pendant une prise d'identité : pour qui l'on agit, dans quel hub,
  // et si le bandeau est replié en languette (même état de session que la v1).
  impersonation?: { target_name: string; hub_name: string; collapsed: boolean } | null;
  // Photo déposée (Compte / profil membre) ; null → initiales dans My Bar et la rail.
  avatar_url?: string | null;
};

export const meQueryKey = ["me"] as const;

// Le serveur dit, dans le HTML, que la session est celle du portail (balise
// `session-kind`) : la barre se choisit avant que /me n'ait répondu.
export function sessionMembreSeuleDeLaPage(doc: Document = document) {
  return doc.querySelector('meta[name="session-kind"]')?.getAttribute("content") === "member_only";
}

export function estSessionMembreSeule(me: Me | undefined, doc: Document = document) {
  return me ? me.session_kind === "member_only" : sessionMembreSeuleDeLaPage(doc);
}

export function useMe() {
  return useQuery({
    queryKey: meQueryKey,
    queryFn: ({ signal }) => api<{ me: Me }>("/me", { signal }).then((r) => r.me),
    staleTime: 5 * 60 * 1000,
  });
}

// « Changer de hub » (v1 `POST /hubs/:id/switch`) : le hub de la session, que lisent les écrans d'un hub (Réglages
// du hub, Administratif, Academy…). Tout ce qui est en cache vient de l'ancien hub : on le relit.
export function useChoisirHub() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (hubId: number) => api<{ current_hub: { id: number; name: string } }>("/my/current_hub", { method: "PUT", body: { hub_id: hubId } }),
    onSuccess: () => client.invalidateQueries(),
  });
}
