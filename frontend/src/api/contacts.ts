import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { sendFile } from "./directUpload";
import type { ContactComment, ContactRecord, ContactForm, NewContact } from "./academyContact";

// La liste de la lentille Contacts (GET /my/contacts), réservée à la lentille
// `contacto` (403 `insufficient_scope` sans elle). Les types suivent l'entrée
// OpenAPI de la même route. Une ligne ne porte que ce que l'écran v1 montre ;
// la cellule « Accès » n'est remplie que pour les admins du hub.

export type ContactAccess = "membre" | "promouvoir" | "sans_email";

export type ContactRow = {
  id: number;
  nom: string;
  initiales: string;
  organisation: boolean;
  ligne: string | null;
  url: string;
  organisations: string[];
  etiquettes: string[];
  acces: ContactAccess | null;
  derniere_visite: string | null;
  jamais_venu: boolean;
  mis_a_jour: string;
  // Of an organisation (null for a person, `logo_url` until one is found).
  logo_url: string | null;
  site: string | null;
  ville: string | null;
  personnes: number | null;
};

export type ContactList = {
  type: "person" | "organisation";
  filtres: { q: string; tag_id: number | null; acces: "on" | "off" | null; tri: "name" | "updated"; sens: "asc" | "desc" };
  etiquettes: { id: number; nom: string }[];
  total: number;
  page: number;
  pages: number;
  par_page: number;
  // Au-delà, l'export CSV est refusé : l'écran le dit au lieu de proposer le lien.
  export_max: number;
  autre_famille: number | null;
  admin: boolean;
  liens: { nouveau: string; doublons: string; fusion: string };
  lignes: ContactRow[];
};

export function useContacts(params: URLSearchParams, enabled = true) {
  const query = params.toString();
  return useQuery<ContactList>({
    queryKey: ["contacts", "liste", query],
    queryFn: ({ signal }) => api<{ contacts_liste: ContactList }>(`/my/contacts${query ? `?${query}` : ""}`, { signal }).then((r) => r.contacts_liste),
    // Filtrer, trier ou changer de page garde la liste affichée le temps de lire la suivante.
    placeholderData: keepPreviousData,
    enabled,
  });
}

// L'export CSV du même filtre (toutes les pages) : un simple lien, le
// navigateur télécharge le fichier avec le cookie de session.
export function urlExport(params: URLSearchParams) {
  const p = new URLSearchParams(params);
  p.delete("page");
  const s = p.toString();
  return `/api/v1/my/contacts/export${s ? `?${s}` : ""}`;
}

// « Promouvoir en membre » (v1 `contacts/_portal_toggle`) : adhésion offerte et
// e-mail de bienvenue. Admins du hub seulement (403 sinon), e-mail requis (422).
export function usePromoteContact() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ id: number; already_member: boolean }>(`/contacto/contacts/${id}/portal_access`, { method: "POST" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["contacts", "liste"] }),
  });
}

// ── La fiche (C2) ───────────────────────────────────────────────────────────
// GET /my/contacts/:id : ce que la fiche v1 `/contacto/contacts/:id` montre.
// `academy` n'est là que pour qui a aussi la lentille Academy.

export type CrmContactRecord = {
  contact: {
    id: number;
    nom: string;
    initiales: string;
    organisation: boolean;
    email: string | null;
    autres_emails: { id: number; email: string }[];
    telephone: string | null;
    tva: string | null;
    linkedin: string | null;
    // Of an organisation: its website, its logo, and whether there is a place to look for one.
    site: string | null;
    logo_url: string | null;
    logo_cherchable: boolean;
    region: string | null;
    derniere_visite: { le: string | null; libelle: string } | null;
    stage: string | null;
    adhesion_declinee: string | null;
    etiquettes: string[];
    liees: { titre: string; contacts: { id: number; nom: string; url: string; logo_url: string | null }[] };
    notes_html: string | null;
  };
  liens: { modifier: string; fusion: string };
  // L'onglet Accès (C4) : admins du hub, personnes seulement.
  onglet_acces: boolean;
  academy: ContactRecord["historique"] | null;
  /** By me. */
  bookmarked: boolean;
  commentable: boolean;
  commentaires: ContactComment[];
  activite: ContactRecord["activite"];
};

export const crmRecordKey = (id: number) => ["contacts", "fiche", id] as const;

export function useCrmRecord(id: number, enabled = true) {
  return useQuery<CrmContactRecord>({
    queryKey: crmRecordKey(id),
    queryFn: ({ signal }) => api<{ contacts_fiche: CrmContactRecord }>(`/my/contacts/${id}`, { signal }).then((r) => r.contacts_fiche),
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

// Le formulaire : création (GET /my/contacts/new) ou modification
// (GET /my/contacts/:id/edit), dans la forme du formulaire Academy.
export function useCrmForm(id: number | null, kind: string | null, enabled = true) {
  return useQuery<ContactForm>({
    queryKey: ["contacts", "formulaire", id ?? `nouveau-${kind ?? ""}`],
    queryFn: ({ signal }) =>
      api<{ contacts_formulaire: ContactForm }>(id ? `/my/contacts/${id}/edit` : `/my/contacts/new${kind ? `?kind=${encodeURIComponent(kind)}` : ""}`, {
        signal,
      }).then((r) => r.contacts_formulaire),
    // Le formulaire ne se relit pas sous les doigts de qui le remplit.
    staleTime: Infinity,
    refetchOnWindowFocus: false,
    enabled: enabled && (id === null || (Number.isInteger(id) && id > 0)),
  });
}

type Saved = { contact: { id: number; nom: string; url: string }; message: string };

export function useCreateContactCrm() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (contact: NewContact) => api<Saved>("/my/contacts", { method: "POST", body: { contact } }),
    // Une étiquette ou une organisation nouvelle : les formulaires gardés se relisent.
    onSuccess: () => {
      client.removeQueries({ queryKey: ["contacts", "formulaire"] });
      return client.invalidateQueries({ queryKey: ["contacts", "liste"] });
    },
  });
}

export function useEditContactCrm(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (contact: NewContact) => api<Saved>(`/my/contacts/${id}`, { method: "PATCH", body: { contact } }),
    onSuccess: () => {
      client.removeQueries({ queryKey: ["contacts", "formulaire"] });
      void client.invalidateQueries({ queryKey: ["contacts", "liste"] });
      return client.invalidateQueries({ queryKey: crmRecordKey(id) });
    },
  });
}

export function useDeleteContactCrm(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api<{ message: string }>(`/my/contacts/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: crmRecordKey(id) });
      client.removeQueries({ queryKey: ["contacts", "formulaire"] });
      return client.invalidateQueries({ queryKey: ["contacts", "liste"] });
    },
  });
}

// The logo of an organisation: searched on its website now, a picture sent, or removed.
export type LogoGesture = { gesture: "search" } | { gesture: "remove" } | { gesture: "send"; file: File };

export function useOrganisationLogo(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: async (g: LogoGesture) => {
      const path = `/my/contacts/${id}/logo`;
      if (g.gesture === "search") return api<{ logo_url: string | null }>(`${path}/search`, { method: "POST" });
      if (g.gesture === "remove") return api<{ logo_url: string | null }>(path, { method: "DELETE" });
      return api<{ logo_url: string | null }>(path, { method: "PUT", body: { signed_id: await sendFile(g.file, { hubId: null }) } });
    },
    onSuccess: () => {
      void client.invalidateQueries({ queryKey: ["contacts", "liste"] });
      return client.invalidateQueries({ queryKey: crmRecordKey(id) });
    },
  });
}

export function useRemoveEmailContact(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (emailId: number) => api(`/my/contacts/${id}/emails/${emailId}`, { method: "DELETE" }),
    onSuccess: () => client.invalidateQueries({ queryKey: crmRecordKey(id) }),
  });
}

export function useCommentContactCrm(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (html: string) => api<{ commentaire: ContactComment; message: string }>(`/my/contacts/${id}/comments`, { method: "POST", body: { body: html } }),
    onSuccess: () => client.invalidateQueries({ queryKey: crmRecordKey(id) }),
  });
}

// ── L'onglet Accès (C4) ─────────────────────────────────────────────────────
// GET /my/contacts/:id/access : qui est cette personne dans CE hub. Admins du
// hub, personnes seulement. Sa clé vit sous ["hub-reglages"] : un geste des
// Réglages (lentille, rôle, départ du hub) la relit sans rien de plus.

export type AccessContact = {
  contact: { id: number; nom: string; prenom: string };
  my_semisto: { etat: ContactAccess };
  compte: boolean;
  hub: {
    id: number;
    nom: string;
    actif: boolean;
    membership_id?: number;
    user_id?: number;
    role?: "admin" | "member";
    // C0: « Ses projets » (own) or « Tous les projets » (all).
    projects_access?: "own" | "all";
    seul_admin?: boolean;
    moi?: boolean;
    lentilles?: string[];
  };
  lentilles: { cle: string; libelle: string }[];
  projets: { id: number; nom: string; url: string; archive: boolean; role: "admin" | "member"; dernier_humain: boolean; groupes: string[] }[];
  projets_ajoutables: { id: number; nom: string }[];
  activer: { possible: boolean; nouveau_compte: boolean };
  // `team` : la prise d'identité d'équipe (cet onglet) ; `member` : son espace
  // membre (nouvel onglet). `partielle` : active ici, mais seul son espace membre s'ouvre.
  prise_identite: { possible: boolean; mode: "team" | "member"; partielle: boolean };
  voit: { espace_membre: boolean; application: boolean; admin: boolean; projets: number; projets_lisibles: number; lentilles: string[] };
};

export const accessKey = (id: number) => ["hub-reglages", "contact-acces", id] as const;

export function useAccessContact(id: number, enabled = true) {
  return useQuery<AccessContact>({
    queryKey: accessKey(id),
    queryFn: ({ signal }) => api<{ contact_acces: AccessContact }>(`/my/contacts/${id}/access`, { signal }).then((r) => r.contact_acces),
    enabled: enabled && Number.isInteger(id) && id > 0,
  });
}

// Un geste de l'onglet rend l'état neuf : on le pose, puis on relit ce qui en
// dépend (les Réglages du hub, `me`, la liste des contacts).
function useAccessAction<V, R extends { contact_acces?: AccessContact }>(id: number, call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: (r) => {
      if (r.contact_acces) client.setQueryData(accessKey(id), r.contact_acces);
      void client.invalidateQueries({ queryKey: ["contacts", "liste"] });
      void client.invalidateQueries({ queryKey: ["me"] });
      return client.invalidateQueries({ queryKey: ["hub-reglages"] });
    },
  });
}

export const useEnableInHub = (id: number) =>
  useAccessAction<void, { contact_acces: AccessContact; invite: boolean }>(id, () => api(`/my/contacts/${id}/access/hub`, { method: "POST" }));

export const useAddToProject = (id: number) =>
  useAccessAction<number, { contact_acces: AccessContact }>(id, (projectId) =>
    api(`/my/contacts/${id}/access/projects`, { method: "POST", body: { project_id: projectId } }),
  );

export const useProjectRemove = (id: number) =>
  useAccessAction<number, { contact_acces: AccessContact }>(id, (projectId) => api(`/my/contacts/${id}/access/projects/${projectId}`, { method: "DELETE" }));

// « Ouvrir My Semisto au nom de » : l'adresse d'un jeton de 5 minutes (espace
// membre), ou la prise d'identité d'équipe déjà ouverte, à recharger (`redirect`).
export type Impersonation =
  | { mode: "member"; url: string; expire_dans: number }
  | { mode: "team"; redirect: string; message: string };

export function useImpersonation(id: number) {
  return useMutation({
    mutationFn: () => api<Impersonation>(`/my/contacts/${id}/access/impersonation`, { method: "POST" }),
  });
}
