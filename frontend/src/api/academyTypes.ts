import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import type { Tab, SessionAcademy } from "./academy";

// Les « Types d'activité » de l'Academy : le catalogue (GET /my/academy/types),
// la fiche d'un type (GET /my/academy/types/:id) et son workflow en lecture
// (GET /my/academy/types/:id/workflow), réservés à la lentille `academio`
// (403 `insufficient_scope` sans elle). Les écritures passent par les routes
// existantes : POST /academio/types, PATCH et DELETE /academio/types/:id. Les types suivent les
// entrées OpenAPI des mêmes routes.

export type BasePrice = { libelle: string; prix_cents: number | null; acompte_cents: number | null };

export type CatalogueType = {
  id: number;
  nom: string;
  couleur: string;
  couleur_nom: string;
  description: string;
  resume: string;
  prix_base: BasePrice | null;
  etapes: number;
  a_venir: number;
  url: string;
  url_workflow: string;
  url_activite: string;
};

export type Catalogue = {
  onglets: Tab[];
  sous_onglets: Tab[];
  actions: { ajouter_type: string };
  types: CatalogueType[];
};

export type Rate = { libelle: string; prix_cents: number | null; acompte_cents: number | null; places: number | null };
export type Pack = { nom: string; prix_cents: number | null; acompte_cents: number | null };

export type CostTemplate = {
  renseigne: boolean;
  participants: number | null;
  marge_pourcent: number;
  cout_total_cents: number | null;
  cout_par_place_cents: number | null;
  prix_conseille_cents: number | null;
  prix_pratique_cents: number | null;
  seuil_participants: number | null;
};

export type TypeRecord = {
  id: number;
  nom: string;
  description: string;
  notes: string;
  // Faux : les notes portent un élément que l'éditeur ne sait pas garder (une vidéo, un cadre intégré). L'écran les montre
  // telles quelles, sans les réécrire, et renvoie vers la page v1 du type (/academio/types/:id/edit), qui reste servie alors.
  // Vrai : l'éditeur reprend les notes, fichiers joints compris (notes_source_html).
  notes_editable?: boolean;
  notes_source_html?: string | null;
  site_web: string;
  question: { texte: string; obligatoire: boolean };
  experience: boolean;
  couleur: string;
  couleurs: { hex: string; nom: string }[];
  tarifs: Rate[];
  packs: Pack[];
  formateurs: number[];
  formateurs_proposables: { id: number; nom: string }[];
  emails: { cle: string; libelle: string; actif: boolean }[];
  modele_couts: CostTemplate;
  sessions_rattachees: number;
  etapes: number;
  liens: { catalogue: string; workflow: string; activite: string; modele_couts: string };
};

// Ce que le formulaire du gabarit lit : la fiche d'un type existant, ou le
// formulaire vide de « Ajouter un type d'activité » (sans `id`).
export type TemplateType = Omit<TypeRecord, "id" | "liens" | "modele_couts" | "sessions_rattachees" | "etapes"> & {
  id?: number;
  liens?: Record<string, string>;
};

// GET /my/academy/types/new : le formulaire vide, pré-rempli comme l'écran v1
// `/academio/types/new` (première couleur libre, formateur·rices proposables).
// `liens.activite` : la page de l'activité du type (v2), `:id` à remplacer.
export type NewType = Omit<TemplateType, "id" | "liens"> & { liens: { catalogue: string; activite: string } };

// GET /my/academy/types/:id/sessions : la page d'une activité du catalogue
// (v1 `/academio/activities/:id`), ses sessions et ses prochaines séances.
export type NextClassSession = { id: number; titre: string; session: string; url: string; debut: string; journee: boolean };
export type PageType = {
  onglets: Tab[];
  sous_onglets: Tab[];
  type: { id: number; nom: string; couleur: string; description: string; site_web: string | null; notes_html: string | null; etapes: number };
  modele_couts: { prix_cents: number | null };
  liens: { catalogue: string; fiche: string; workflow: string; modele_couts: string; organiser: string };
  a_venir: SessionAcademy[];
  passees: SessionAcademy[];
  prochaines_seances: NextClassSession[];
};

export type Kind = "task" | "email" | "event";
export type ActionWorkflow = {
  id: number;
  genre: Kind;
  genre_libelle: string;
  titre: string;
  role: string | null;
  echeance_jours: number | null;
  verification: string | null;
  destinataires: string[];
  objet: string;
  message: string;
  // Le message avec ses fichiers joints (`<action-text-attachment sgid>`), que l'éditeur reprend ; faux : l'écran le garde tel quel.
  message_editable?: boolean;
  message_source_html?: string | null;
  envoi: string;
  rattrapage: boolean;
  duree_minutes: number | null;
  variables_inconnues: string[];
};
export type StepType = {
  id: number;
  titre: string;
  phase: string;
  ancre: string;
  decalage: number;
  heure: string;
  moment: string;
  moment_phrase: string;
  actions: ActionWorkflow[];
};
export type AlreadyInPlace = { cle: string; libelle: string; moment: string; texte: string; actif: boolean; remplace: boolean };
export type PhaseWorkflow = { cle: string; libelle: string; indice: string; etapes: StepType[]; deja_en_place: AlreadyInPlace[] };
export type Choice = { cle: string; libelle: string };

export type WorkflowOfType = {
  type: { id: number; nom: string; couleur: string; url: string; url_activite: string };
  copier_depuis: { id: number; nom: string }[];
  roles: { cle: string; libelle: string; choisi: number | null; vide: string }[];
  personnes: { id: number; nom: string }[];
  options: {
    phases: Choice[];
    ancres: Choice[];
    ancres_par_phase: Record<string, string>;
    genres: Choice[];
    roles: Choice[];
    destinataires: Choice[];
    verifications: Choice[];
    envois: Choice[];
    variables: string[];
  };
  phases: PhaseWorkflow[];
};

// Une action telle que l'API l'écrit (`id` pour la garder, `_destroy` pour la
// retirer, sans `id` pour l'ajouter), comme le formulaire v1.
export type WrittenAction = {
  id?: number;
  _destroy?: boolean;
  kind: Kind;
  position: number;
  title: string;
  assignee_role?: string;
  due_offset_days?: number | null;
  auto_check?: string;
  recipients?: string[];
  subject?: string;
  body?: string;
  send_mode?: string;
  catch_up?: boolean;
  duration_minutes?: number | null;
};
export type WrittenStep = { title: string; phase: string; anchor: string; offset_days: number; at_time: string; actions: WrittenAction[]; insert_after_id?: number };

// Ce que PATCH /academio/types/:id accepte (TrainingType::EDITABLE_ATTRIBUTES).
// Tarifs et packs voyagent en lignes « libellé | prix | acompte | places »,
// comme le formulaire v1 : le modèle les relit avec le même analyseur.
export type ChangeType = {
  name: string;
  description: string;
  notes?: string;
  website_url: string;
  registration_question: string;
  registration_question_required: boolean;
  experience: boolean;
  color: string;
  default_categories: string;
  default_packs: string;
  trainer_ids: number[];
  email_settings: Record<string, boolean>;
};

export const catalogueKey = ["academy", "types"] as const;
export const newKey = ["academy", "types", "new"] as const;
export const recordKey = (id: number) => ["academy", "types", id] as const;
export const workflowKey = (id: number) => ["academy", "types", id, "workflow"] as const;
export const pageKey = (id: number) => ["academy", "types", id, "sessions"] as const;

export function useCatalogue(enabled = true) {
  return useQuery({
    queryKey: catalogueKey,
    queryFn: ({ signal }) => api<{ academy_types: Catalogue }>("/my/academy/types", { signal }).then((r) => r.academy_types),
    enabled,
  });
}

export function useNewType(enabled = true) {
  return useQuery({
    queryKey: newKey,
    queryFn: ({ signal }) => api<{ academy_type_nouveau: NewType }>("/my/academy/types/new", { signal }).then((r) => r.academy_type_nouveau),
    enabled,
  });
}

export function useRecordType(id: number, enabled = true) {
  return useQuery({
    queryKey: recordKey(id),
    queryFn: ({ signal }) => api<{ academy_type: TypeRecord }>(`/my/academy/types/${id}`, { signal }).then((r) => r.academy_type),
    enabled,
  });
}

export function usePageType(id: number, enabled = true) {
  return useQuery({
    queryKey: pageKey(id),
    queryFn: ({ signal }) => api<{ academy_type_sessions: PageType }>(`/my/academy/types/${id}/sessions`, { signal }).then((r) => r.academy_type_sessions),
    enabled,
  });
}

export function useWorkflowType(id: number, enabled = true) {
  return useQuery({
    queryKey: workflowKey(id),
    queryFn: ({ signal }) => api<{ academy_workflow: WorkflowOfType }>(`/my/academy/types/${id}/workflow`, { signal }).then((r) => r.academy_workflow),
    enabled,
  });
}

export function useEditType(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: ChangeType) => api(`/academio/types/${id}`, { method: "PATCH", body: body }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

// POST /academio/types : mêmes champs que la modification.
export function useCreateType() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (body: ChangeType) => api<{ type: { id: number } }>("/academio/types", { method: "POST", body: body }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy"] }),
  });
}

export function useDeleteType(id: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: () => api(`/academio/types/${id}`, { method: "DELETE" }),
    onSuccess: () => {
      client.removeQueries({ queryKey: recordKey(id) });
      return client.invalidateQueries({ queryKey: ["academy"] });
    },
  });
}

// « 1 450 € », « 95,50 € ».
export function euros(cents: number | null | undefined): string | null {
  if (cents === null || cents === undefined) return null;
  return new Intl.NumberFormat("fr-BE", { style: "currency", currency: "EUR", minimumFractionDigits: cents % 100 === 0 ? 0 : 2 }).format(cents / 100);
}


// Une cellule de ligne : sans « | » (le séparateur) ni retour à la ligne.
const cell = (text: string) => text.replace(/[|\r\n]+/g, " ").replace(/\s+/g, " ").trim();

export const rateRows = (rates: { libelle: string; prix: string; acompte: string; places: string }[]) =>
  rates
    .filter((t) => t.libelle.trim())
    .map((t) => [t.libelle, t.prix, t.acompte, t.places].map(cell).join(" | "))
    .join("\n");

export const packRows = (packs: { nom: string; prix: string; acompte: string }[]) =>
  packs
    .filter((p) => p.nom.trim())
    .map((p) => [p.nom, p.prix, p.acompte].map(cell).join(" | "))
    .join("\n");

// ── Le workflow, en écriture (routes /academio/types/:id/workflow/…) ────────

function useWorkflowWriting<V>(call: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "types"] }),
  });
}

const base = (typeId: number) => `/academio/types/${typeId}/workflow`;

export const useFillWorkflow = (typeId: number) =>
  useWorkflowWriting<{ depuis: number | null }>(({ depuis: from }) =>
    from === null ? api(`${base(typeId)}/seed`, { method: "POST" }) : api(`${base(typeId)}/copy`, { method: "POST", body: { from: from } }),
  );

export function useSaveStep(typeId: number) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: ({ id, etape: step }: { id: number | null; etape: WrittenStep }) =>
      api<{ step: { id: number } }>(id === null ? `${base(typeId)}/steps` : `${base(typeId)}/steps/${id}`, { method: id === null ? "POST" : "PATCH", body: step }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["academy", "types"] }),
  });
}

export const useDeleteStep = (typeId: number) =>
  useWorkflowWriting<number>((id) => api(`${base(typeId)}/steps/${id}`, { method: "DELETE" }));

export const useMoveStep = (typeId: number) =>
  useWorkflowWriting<{ id: number; sens: "up" | "down" }>(({ id, sens: direction }) =>
    api(`${base(typeId)}/steps/${id}/move`, { method: "PATCH", body: { direction: direction } }),
  );

export const useRolesWorkflow = (typeId: number) =>
  useWorkflowWriting<Record<string, number | "">>((roles) => api(`${base(typeId)}/roles`, { method: "PATCH", body: { roles } }));

// Allumer ou éteindre un email déjà en place : le même réglage que la fiche du type.
export const useAlreadyEmailInPlace = (typeId: number) =>
  useWorkflowWriting<{ cle: string; actif: boolean }>(({ cle: key, actif: active }) =>
    api(`/academio/types/${typeId}`, { method: "PATCH", body: { email_settings: { [key]: active } } }),
  );
