import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Colonnes, Option } from "./administratif";

// Les Membres de l'ASBL (GET /my/administration/members et /membres/:id),
// réservés à la lentille `administratio`, comme l'écran v1. Les gestes de la
// fiche passent par /administratio/members/:id/…, qui appellent les mêmes
// méthodes de modèle que la v1 : un changement de type AJOUTE une ligne datée
// au journal, il ne réécrit jamais l'histoire (registre légal de l'ASBL).

export type StatutCotisation = Option & { demande_le: string | null; payee_le: string | null; rappel_le: string | null };

export type LigneMembre = {
  id: number;
  member: string;
  autres_adresses: number;
  email: string | null;
  type: Option;
  joined_on: string | null;
  effectif_since: string | null;
  fee: StatutCotisation;
  fee_due: number | null;
  account: boolean;
  address: string | null;
  address_multiligne: boolean;
  left_on: string | null;
  valeurs: { joined_on: string | null; address: string };
};

export type ListeMembres = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  colonnes: Colonnes;
  filtres: { membership_type: string | null; fee_status: string | null };
  compteurs: { types: Record<string, number>; cotisations: Record<string, number> };
  lignes: LigneMembre[];
  total: number;
  totaux: { fee_due: number };
  aucun: boolean;
  options: { types: Option[]; cotisations: Option[]; sorties: Option[] };
  // A17 : l'admin du hub décide les demandes et lance les envois groupés.
  admin: boolean;
  demandes: DemandeEffectif[];
  prochaine_ag: string | null;
  // null : pas admin du hub (seul un admin envoie).
  envois: EnvoisGroupes | null;
  liens: { nouveau: string; promouvoir: string; bareme: string };
};

export type DemandeEffectif = { id: number; nom: string; demandee_le: string; motivation: string | null };

export type EnvoisGroupes = {
  // nombre : les demandes qui partiraient aujourd'hui (mêmes règles que l'envoi).
  campagne: { jusqu_au: string; nombre: number };
  valeur: number;
  invitation: number;
  invitation_en_attente: number;
};

export type FicheMembre = {
  id: number;
  nom: string;
  email: string | null;
  type: Option;
  cotisation: Option;
  joined_on: string | null;
  effectif_since: string | null;
  compte: boolean;
  compte_en_silence: boolean;
  structure: string | null;
  registre: { address: string; left_on: string | null; leave_reason: string | null; raison: string | null };
  journal_types: { type: string; effective_on: string }[];
  cotisations: { id: number; du: string; au: string; montant_cents: number; statut: string; payee_le: string | null }[];
  a_regler: {
    id: number;
    montant_cents: number;
    du: string;
    au: string;
    demande_le: string | null;
    rappel_le: string | null;
    rappel_possible: boolean;
  } | null;
  adresses: {
    // null : un admin du hub les gère ici. Sinon pourquoi pas : la personne a un
    // compte (elle les gère dans « Mon compte »), ou on n'est pas admin du hub.
    refus: { code: "compte_gere_par_la_personne" | "admins_seulement"; message: string } | null;
    principale: string | null;
    secondaires: { id: number; email: string; confirmee: boolean }[];
  };
};

export const FILTRES_MEMBRES = ["structure_id", "fiscal_year", "membership_type", "fee_status"] as const;

export function requeteMembres(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const cle of FILTRES_MEMBRES) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return `/my/administration/members${q ? `?${q}` : ""}`;
}

export function useMembres(params: URLSearchParams, actif: boolean) {
  const chemin = requeteMembres(params);
  return useQuery<ListeMembres>({
    queryKey: ["administratif", "membres", chemin],
    queryFn: ({ signal }) => api<{ administratif_membres: ListeMembres }>(chemin, { signal }).then((r) => r.administratif_membres),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export function useMembre(id: number | null) {
  return useQuery<FicheMembre>({
    queryKey: ["administratif", "membre", id],
    queryFn: ({ signal }) => api<{ membre: FicheMembre }>(`/my/administration/members/${id}`, { signal }).then((r) => r.membre),
    enabled: id !== null,
  });
}

// UNE cellule du tableau (date d'adhésion ou domicile), comme la v1.
export function enregistrerChampMembre(id: number, champ: string, valeur: string | string[]) {
  return api<{ ligne: LigneMembre }>(`/my/administration/members/${id}/field`, { method: "PATCH", body: { field: champ, value: valeur } }).then((r) => r.ligne);
}

const geste = (id: number, nom: string) => `/administratio/members/${id}/${nom}`;

// Le type change à une date : une ligne de plus au journal des types.
export const changerType = (id: number, type: string, date: string) =>
  api<unknown>(geste(id, "change_type"), { method: "PATCH", body: { membership_type: type, effective_on: date } });
export const marquerPayee = (id: number, date: string) => api<unknown>(geste(id, "mark_fee_paid"), { method: "PATCH", body: { paid_on: date } });
export const envoyerRappel = (id: number) => api<unknown>(geste(id, "send_fee_reminder"), { method: "POST" });
export const enregistrerRegistre = (id: number, registre: { address: string; left_on: string; leave_reason: string }) =>
  api<unknown>(geste(id, "update_registry"), { method: "PATCH", body: registre });
// Ajouter un membre à la main (v1 `members#new` et `create`) : nom + e-mail ; le
// membre global est créé ou retrouvé, puis son adhésion dans le hub. Rend l'adhésion.
export const ajouterMembre = (corps: { name: string; email: string; membership_type: string; joined_on: string }) =>
  api<{ member_enrollment: { id: number } }>("/administratio/members", { method: "POST", body: corps }).then((r) => r.member_enrollment);
export const creerCompte = (id: number) => api<{ email_sent: boolean }>(geste(id, "create_user_account"), { method: "POST" });

const adresses = (id: number, suite = "") => `/my/administration/members/${id}/addresses${suite}`;

export const ajouterAdresse = (id: number, email: string) => api<{ membre: FicheMembre }>(adresses(id), { method: "POST", body: { email } }).then((r) => r.membre);
export const retirerAdresse = (id: number, emailId: number) => api<{ membre: FicheMembre }>(adresses(id, `/${emailId}`), { method: "DELETE" }).then((r) => r.membre);
export const renvoyerLien = (id: number, emailId: number) =>
  api<{ membre: FicheMembre }>(adresses(id, `/${emailId}/resend`), { method: "POST" }).then((r) => r.membre);
export const rendrePrincipale = (id: number, emailId: number) =>
  api<{ membre: FicheMembre }>(adresses(id, `/${emailId}/primary`), { method: "PATCH" }).then((r) => r.membre);

// ── A17 : les gestes de masse (réservés aux admins du hub) ───────────────────

// Une demande « devenir effectif » se décide : acceptée à une date (par défaut
// celle de la prochaine AG), ou déclinée (la personne reste adhérente).
export const accepterDemande = (id: number, date: string) =>
  api<unknown>(`/administratio/full-member-requests/${id}/accept`, { method: "PATCH", body: { effective_on: date } });
export const declinerDemande = (id: number) => api<unknown>(`/administratio/full-member-requests/${id}/decline`, { method: "PATCH" });

// Les trois envois groupés : idempotents, chacun dit combien sont partis.
export type Envoi = "fee_campaign" | "conversion_value_emails" | "conversion_invitations";
export const envoyerGroupe = (envoi: Envoi) => api<{ sent: number }>(`/administratio/members/${envoi}`, { method: "POST" }).then((r) => r.sent);

export type Promotion = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  admin: boolean;
  // null : pas admin du hub (les adresses des contacts ne sortent pas).
  contacts: { id: number; nom: string; email: string }[] | null;
  // La fin de l'adhésion offerte qu'ouvre une promotion.
  offerte_jusqu_au: string;
};

export function usePromotion(actif: boolean) {
  return useQuery<Promotion>({
    queryKey: ["administratif", "promotion"],
    queryFn: ({ signal }) => api<{ administratif_promotion: Promotion }>("/my/administration/members/contacts", { signal }).then((r) => r.administratif_promotion),
    enabled: actif,
  });
}

export const promouvoirContacts = (ids: number[], bienvenue: boolean) =>
  api<{ promoted: number }>("/administratio/members/promote_contacts", { method: "POST", body: { contact_ids: ids, send_welcome: bienvenue } }).then((r) => r.promoted);

export type LigneBareme = {
  id: number;
  type: Option;
  structure: string | null;
  montant_cents: number;
  du: string;
  au: string | null;
  commencee: boolean;
};

export type Bareme = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  admin: boolean;
  lignes: LigneBareme[];
  options: { types: Option[]; structures: Option[]; structure_defaut: string | null };
  nouvelle: { type: string; du: string };
};

export function useBareme(actif: boolean) {
  return useQuery<Bareme>({
    queryKey: ["administratif", "bareme"],
    queryFn: ({ signal }) => api<{ administratif_bareme: Bareme }>("/my/administration/members/fee-scale", { signal }).then((r) => r.administratif_bareme),
    enabled: actif,
  });
}

export type NouvellePeriode = { membership_type: string; amount_euros: string; valid_from: string; valid_until: string; structure_id: string };
export const ajouterPeriode = (p: NouvellePeriode) =>
  api<{ rate: { id: number } }>("/administratio/membership_fee_rates", {
    method: "POST",
    body: { ...p, valid_until: p.valid_until || undefined, structure_id: p.structure_id || undefined },
  }).then((r) => r.rate);
export const supprimerPeriode = (id: number) => api<unknown>(`/administratio/membership_fee_rates/${id}`, { method: "DELETE" });
