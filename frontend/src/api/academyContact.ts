import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Onglet } from "./academy";

// La fiche d'un contact vue depuis l'Academy (GET /my/academy/contacts/:id), son
// formulaire de création (GET /my/academy/contacts/new, POST /my/academy/contacts)
// et son fil (POST /my/academy/contacts/:id/comments), réservés à la lentille
// `academio`. Les types suivent les entrées OpenAPI des mêmes routes ; la fiche
// porte ce que l'écran v1 `/academio/contacts/:id` montre, rien de plus.

export type Echeance = {
  id: number;
  montant_cents: number;
  echeance: string | null;
  libelle: string | null;
  etat: "paid" | "overdue" | "partial" | "upcoming";
  etat_libelle: string;
};

export type SessionSuivie = {
  session: { id: number; nom: string; url: string };
  du: string | null;
  au: string | null;
  statut: string;
  statut_libelle: string;
  retours: number;
  paye_cents: number;
  reste_cents: number;
  echeancier: Echeance[] | null;
  encaisser_url: string | null;
};

export type CommentaireContact = { id: number; auteur: { id: number; nom: string } | null; cree_le: string; body_html: string | null };

export type FicheContact = {
  onglets: Onglet[];
  contact: {
    id: number;
    nom: string;
    initiales: string;
    organisation: boolean;
    email: string | null;
    telephone: string | null;
    tva: string | null;
    linkedin: string | null;
    region: string | null;
    derniere_visite: { le: string | null; libelle: string } | null;
    stage: string | null;
    adhesion_declinee: string | null;
    etiquettes: string[];
    liees: { titre: string; contacts: { id: number; nom: string; url: string | null }[] };
    notes_html: string | null;
    modifier_url: string;
  };
  historique: {
    suivies: SessionSuivie[];
    animees: { id: number; nom: string; url: string; du: string | null; au: string | null }[];
  };
  /** By me. */
  bookmarked: boolean;
  commentable: boolean;
  commentaires: CommentaireContact[];
  activite: { id: number; acteur: string | null; action: string; le: string }[];
};

export const ficheContactKey = (id: number) => ["academy", "contact", id] as const;

export function useFicheContact(id: number, enabled = true) {
  return useQuery<FicheContact>({
    queryKey: ficheContactKey(id),
    queryFn: ({ signal }) => api<{ academy_contact: FicheContact }>(`/my/academy/contacts/${id}`, { signal }).then((r) => r.academy_contact),
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

// Commenter : la fiche se recharge (le fil et le journal d'activité), et la
// promesse d'invalidation garde le geste « en cours » jusque-là.
export function useCommenterContact(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (html: string) =>
      api<{ commentaire: CommentaireContact; message: string }>(`/my/academy/contacts/${id}/comments`, { method: "POST", body: { body: html } }),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: ["academy", "annuaire"] });
      return client.invalidateQueries({ queryKey: ficheContactKey(id) });
    },
  });
}

export type ValeursContact = {
  kind: "person" | "organisation";
  organisation_name: string;
  first_name: string;
  last_name: string;
  email: string;
  phone: string;
  tag_list: string;
};

export type FormulaireContact = {
  onglets: Onglet[];
  titre: string;
  role: "facilitator" | null;
  aide: string;
  retour: { libelle: string; url: string };
  valeurs: ValeursContact & Partial<Omit<NouveauContact, keyof ValeursContact>>;
  etiquettes_du_hub: string[];
  // Le formulaire de modification (GET /my/academy/contacts/:id/edit) seulement.
  contact_id?: number;
  notes_html?: string;
  // Les notes avec leurs fichiers joints (`<action-text-attachment sgid>`), que l'éditeur reprend ; faux : les notes se modifient en v1.
  notes_editable?: boolean;
  notes_source_html?: string | null;
  organisations?: { id: number; nom: string }[];
  organisations_liees?: number[];
};

export function useFormulaireContact(params: URLSearchParams, enabled = true) {
  const requete = params.toString();
  return useQuery<FormulaireContact>({
    queryKey: ["academy", "contact-form", requete],
    queryFn: ({ signal }) =>
      api<{ academy_contact_form: FormulaireContact }>(`/my/academy/contacts/new${requete ? `?${requete}` : ""}`, { signal }).then(
        (r) => r.academy_contact_form,
      ),
    // Le formulaire ne se relit pas sous les doigts de qui le remplit.
    staleTime: Infinity,
    refetchOnWindowFocus: false,
    enabled,
  });
}

// Le corps du POST : les champs de la v1 (`ContactAttributesWritable`).
export type NouveauContact = Partial<ValeursContact> & {
  vat_number?: string;
  street?: string;
  postal_code?: string;
  city?: string;
  country?: string;
  linkedin_url?: string;
  website_url?: string;
  region?: string;
  internship_invited?: boolean;
  send_internship_invitation?: boolean;
  notes?: string;
  // À la modification d'une personne : ses organisations liées, et celles à créer.
  organisation_ids?: number[];
  new_organisation_names?: string;
};

export function useCreerContact() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (contact: NouveauContact) =>
      api<{ contact: { id: number; nom: string; url: string }; message: string }>("/my/academy/contacts", { method: "POST", body: { contact } }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "annuaire"] }),
  });
}

export const formulaireEditionKey = (id: number) => ["academy", "contact-form", "edit", id] as const;

export function useFormulaireEditionContact(id: number, enabled = true) {
  return useQuery<FormulaireContact>({
    queryKey: formulaireEditionKey(id),
    queryFn: ({ signal }) =>
      api<{ academy_contact_form: FormulaireContact }>(`/my/academy/contacts/${id}/edit`, { signal }).then((r) => r.academy_contact_form),
    staleTime: Infinity,
    refetchOnWindowFocus: false,
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

// PATCH /my/academy/contacts/:id : la fiche et l'annuaire se relisent.
export function useModifierContact(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (contact: NouveauContact) =>
      api<{ contact: { id: number; nom: string; url: string }; message: string }>(`/my/academy/contacts/${id}`, { method: "PATCH", body: { contact } }),
    onSuccess: () => {
      client.removeQueries({ queryKey: formulaireEditionKey(id) });
      void client.invalidateQueries({ queryKey: ["academy", "annuaire"] });
      return client.invalidateQueries({ queryKey: ficheContactKey(id) });
    },
  });
}

// Ce qu'un n° de TVA dit d'une entreprise (GET /my/academy/contacts/vat, v1
// `/vat_lookup`) : VIES pour le nom et l'adresse du siège, Recommand pour
// Peppol. `found` et `peppol` valent null quand la source n'a pas répondu.
export type RegistreTva = {
  vat_number: string;
  found: boolean | null;
  name: string | null;
  street: string | null;
  postal_code: string | null;
  city: string | null;
  country: string | null;
  peppol: boolean | null;
  peppol_address: string | null;
};

// `base` : le registre lu par la lentille Academy, Contacts ou Administratif
// (la fiche client d'une facture), chacune sous sa propre garde.
export type BaseRegistreTva = "/my/academy/contacts" | "/my/contacts" | "/my/administration";

const CHEMIN_REGISTRE: Record<BaseRegistreTva, string> = {
  "/my/academy/contacts": "/my/academy/contacts/vat",
  "/my/contacts": "/my/contacts/vat",
  "/my/administration": "/my/administration/vat-registry",
};

export function useRegistreTva(numero: string | null, base: BaseRegistreTva = "/my/academy/contacts") {
  return useQuery({
    queryKey: ["academy", "tva", base, numero],
    queryFn: ({ signal }) => api<{ vat_lookup: RegistreTva }>(`${CHEMIN_REGISTRE[base]}?number=${encodeURIComponent(numero ?? "")}`, { signal }).then((r) => r.vat_lookup),
    enabled: !!numero,
    retry: false,
    staleTime: 5 * 60 * 1000,
  });
}
