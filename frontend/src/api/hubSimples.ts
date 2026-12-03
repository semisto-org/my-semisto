import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { CadreReglages } from "./hubReglages";

// Les réglages simples et les intégrations du hub (C7) : la lecture de chaque
// écran (GET /my/hub/reglages/{simples,nova,jetons}) et ses gestes. Les
// écritures passent par /hub_settings (mêmes méthodes que la v1), sauf la
// révocation d'un jeton. Admins du hub seulement. Les types suivent l'OpenAPI.

export type ReglagesSimples = CadreReglages & {
  langue: { actuelle: string; choix: { cle: string; libelle: string }[] };
  finances: { mois_securite: number | string; taux_horaire: string | null };
  fiscalite: { taux_tva: string; tarif_km: string; plafond_km: string | null; au_dessus_du_plafond: boolean };
  google: { allume: boolean; configure: boolean; manque: string[]; compte: string };
  accueil: { allume: boolean; adresse: string | null; en_attente: { id: number; nom: string }[] };
};

export type Savoir = {
  id: number;
  titre: string;
  usage: string | null;
  kind: "savoir" | "minutes_template";
  type_reunion: { id: number; nom: string } | null;
  actif: boolean;
  propose: boolean;
  propose_par: string | null;
  propose_le: string;
  modifie_le: string;
  corps_html: string;
  edition_v1: string | null;
};

export type Depot = { id: number; url: string; actif: boolean; jeton: boolean };

export type ReglagesNova = CadreReglages & {
  propositions: Savoir[];
  savoirs: Savoir[];
  gabarits: Savoir[];
  globaux: { id: number; titre: string; usage: string | null }[];
  depots: Depot[];
  depots_globaux: Depot[];
  types_reunion: { id: number; nom: string }[];
  max_corps: number;
};

export type Jeton = {
  id: number;
  nom: string;
  personne: string | null;
  scopes: string[];
  cree_le: string;
  dernier_usage: string;
  revoque: boolean;
  expire: boolean;
};

export type ReglagesJetons = CadreReglages & { jetons: Jeton[]; emettre_url: string };

const CLE = ["hub-reglages"] as const;

function useLire<T>(ecran: string, enveloppe: string, enabled: boolean) {
  return useQuery({
    queryKey: [...CLE, ecran],
    queryFn: ({ signal }) => api<Record<string, T>>(`/my/hub/reglages/${ecran}`, { signal }).then((r) => r[enveloppe]!),
    enabled,
  });
}

export const useReglagesSimples = (enabled = true) => useLire<ReglagesSimples>("simples", "hub_reglages_simples", enabled);
export const useReglagesNova = (enabled = true) => useLire<ReglagesNova>("nova", "hub_reglages_nova", enabled);
export const useReglagesJetons = (enabled = true) => useLire<ReglagesJetons>("jetons", "hub_reglages_jetons", enabled);

// Tout geste relit les écrans des réglages (la langue change aussi `me`).
function useEcriture<V, R>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: [...CLE] }), client.invalidateQueries({ queryKey: ["me"] })]),
  });
}

export const useLangue = () => useEcriture<string, unknown>((default_locale) => api("/hub_settings/locale", { method: "PATCH", body: { default_locale } }));

export const useFinances = () =>
  useEcriture<{ safety_months: string; reference_hourly_rate_euros: string }, unknown>((v) => api("/hub_settings/finances", { method: "PATCH", body: v }));

export const useFiscalite = () =>
  useEcriture<{ vat_rates_text: string; mileage_rate_euros: string }, unknown>((v) => api("/hub_settings/fiscality", { method: "PATCH", body: v }));

export const useGoogle = () => useEcriture<boolean, unknown>((enabled) => api("/hub_settings/google_calendar", { method: "PATCH", body: { enabled } }));

export const useAccueil = () => useEcriture<boolean, unknown>((enabled) => api("/hub_settings/welcome_screen", { method: "PATCH", body: { enabled } }));

export type SavoirSaisi = { title: string; usage: string; kind: Savoir["kind"]; meeting_type_id: number | null; enabled?: boolean; body: string };

export const useEnregistrerSavoir = () =>
  useEcriture<{ id: number | null; champs: SavoirSaisi }, { nova_skill: { id: number } }>(({ id, champs }) =>
    id ? api(`/hub_settings/nova_skills/${id}`, { method: "PATCH", body: { nova_skill: champs } }) : api("/hub_settings/nova_skills", { method: "POST", body: { nova_skill: champs } }),
  );

export const useBasculerSavoir = () => useEcriture<number, unknown>((id) => api(`/hub_settings/nova_skills/${id}/toggle`, { method: "PATCH" }));
export const useValiderSavoir = () => useEcriture<number, unknown>((id) => api(`/hub_settings/nova_skills/${id}/approve`, { method: "PATCH" }));
export const useRetirerSavoir = () => useEcriture<number, unknown>((id) => api(`/hub_settings/nova_skills/${id}`, { method: "DELETE" }));

export const useAjouterDepot = () =>
  useEcriture<{ repo_url: string; access_token: string }, unknown>((v) => api("/hub_settings/nova_skill_repos", { method: "POST", body: { nova_skill_repo: v } }));
export const useRetirerDepot = () => useEcriture<number, unknown>((id) => api(`/hub_settings/nova_skill_repos/${id}`, { method: "DELETE" }));

export const useRevoquerJeton = () => useEcriture<number, { jeton: Jeton }>((id) => api(`/my/hub/reglages/jetons/${id}`, { method: "DELETE" }));
