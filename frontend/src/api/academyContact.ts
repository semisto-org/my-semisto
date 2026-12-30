import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab } from "./academy";

// La fiche d'un contact vue depuis l'Academy (GET /my/academy/contacts/:id), son
// formulaire de création (GET /my/academy/contacts/new, POST /my/academy/contacts)
// et son fil (POST /my/academy/contacts/:id/comments), réservés à la lentille
// `academio`. Les types suivent les entrées OpenAPI des mêmes routes ; la fiche
// porte ce que l'écran v1 `/academio/contacts/:id` montre, rien de plus.

export type DueDate = {
  id: number;
  montant_cents: number;
  echeance: string | null;
  libelle: string | null;
  etat: "paid" | "overdue" | "partial" | "upcoming";
  etat_libelle: string;
};

export type FollowedSession = {
  session: { id: number; nom: string; url: string };
  du: string | null;
  au: string | null;
  statut: string;
  statut_libelle: string;
  retours: number;
  paye_cents: number;
  reste_cents: number;
  echeancier: DueDate[] | null;
  encaisser_url: string | null;
};

export type ContactComment = { id: number; auteur: { id: number; nom: string } | null; cree_le: string; body_html: string | null };

export type ContactRecord = {
  onglets: Tab[];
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
    suivies: FollowedSession[];
    animees: { id: number; nom: string; url: string; du: string | null; au: string | null }[];
  };
  /** By me. */
  bookmarked: boolean;
  commentable: boolean;
  commentaires: ContactComment[];
  activite: { id: number; acteur: string | null; action: string; le: string }[];
};

export const contactRecordKey = (id: number) => ["academy", "contact", id] as const;

export function useContactRecord(id: number, enabled = true) {
  return useQuery<ContactRecord>({
    queryKey: contactRecordKey(id),
    queryFn: ({ signal }) => api<{ academy_contact: ContactRecord }>(`/my/academy/contacts/${id}`, { signal }).then((r) => r.academy_contact),
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

// Commenter : la fiche se recharge (le fil et le journal d'activité), et la
// promesse d'invalidation garde le geste « en cours » jusque-là.
export function useCommentContact(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (html: string) =>
      api<{ commentaire: ContactComment; message: string }>(`/my/academy/contacts/${id}/comments`, { method: "POST", body: { body: html } }),
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: ["academy", "annuaire"] });
      return client.invalidateQueries({ queryKey: contactRecordKey(id) });
    },
  });
}

export type ContactValues = {
  kind: "person" | "organisation";
  organisation_name: string;
  first_name: string;
  last_name: string;
  email: string;
  phone: string;
  tag_list: string;
};

export type ContactForm = {
  onglets: Tab[];
  titre: string;
  role: "facilitator" | null;
  aide: string;
  retour: { libelle: string; url: string };
  valeurs: ContactValues & Partial<Omit<NewContact, keyof ContactValues>>;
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

export function useContactForm(params: URLSearchParams, enabled = true) {
  const query = params.toString();
  return useQuery<ContactForm>({
    queryKey: ["academy", "contact-form", query],
    queryFn: ({ signal }) =>
      api<{ academy_contact_form: ContactForm }>(`/my/academy/contacts/new${query ? `?${query}` : ""}`, { signal }).then(
        (r) => r.academy_contact_form,
      ),
    // Le formulaire ne se relit pas sous les doigts de qui le remplit.
    staleTime: Infinity,
    refetchOnWindowFocus: false,
    enabled,
  });
}

// Le corps du POST : les champs de la v1 (`ContactAttributesWritable`).
export type NewContact = Partial<ContactValues> & {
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

export function useCreateContact() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (contact: NewContact) =>
      api<{ contact: { id: number; nom: string; url: string }; message: string }>("/my/academy/contacts", { method: "POST", body: { contact } }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "annuaire"] }),
  });
}

export const editingFormKey = (id: number) => ["academy", "contact-form", "edit", id] as const;

export function useContactEditingForm(id: number, enabled = true) {
  return useQuery<ContactForm>({
    queryKey: editingFormKey(id),
    queryFn: ({ signal }) =>
      api<{ academy_contact_form: ContactForm }>(`/my/academy/contacts/${id}/edit`, { signal }).then((r) => r.academy_contact_form),
    staleTime: Infinity,
    refetchOnWindowFocus: false,
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

// PATCH /my/academy/contacts/:id : la fiche et l'annuaire se relisent.
export function useEditContact(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (contact: NewContact) =>
      api<{ contact: { id: number; nom: string; url: string }; message: string }>(`/my/academy/contacts/${id}`, { method: "PATCH", body: { contact } }),
    onSuccess: () => {
      client.removeQueries({ queryKey: editingFormKey(id) });
      void client.invalidateQueries({ queryKey: ["academy", "annuaire"] });
      return client.invalidateQueries({ queryKey: contactRecordKey(id) });
    },
  });
}

// Ce qu'un n° de TVA dit d'une entreprise (GET /my/academy/contacts/vat, v1
// `/vat_lookup`) : VIES pour le nom et l'adresse du siège, Recommand pour
// Peppol. `found` et `peppol` valent null quand la source n'a pas répondu.
export type RegistreVat = {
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
export type BaseRegistreVat = "/my/academy/contacts" | "/my/contacts" | "/my/administration";

const REGISTRE_PATH: Record<BaseRegistreVat, string> = {
  "/my/academy/contacts": "/my/academy/contacts/vat",
  "/my/contacts": "/my/contacts/vat",
  "/my/administration": "/my/administration/vat-registry",
};

export function useRegistreVat(number: string | null, base: BaseRegistreVat = "/my/academy/contacts") {
  return useQuery({
    queryKey: ["academy", "tva", base, number],
    queryFn: ({ signal }) => api<{ vat_lookup: RegistreVat }>(`${REGISTRE_PATH[base]}?number=${encodeURIComponent(number ?? "")}`, { signal }).then((r) => r.vat_lookup),
    enabled: !!number,
    retry: false,
    staleTime: 5 * 60 * 1000,
  });
}
