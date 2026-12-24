import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les Réglages du hub (C5) : la lecture de chaque écran (GET /my/hub/reglages/…)
// et ses gestes. Ceux qui existaient déjà passent par /hub_settings (rôle,
// retirer, inviter, « dans quels projets ? », retirer l'avatar, groupes) ; les
// autres par /my/hub/reglages (lentilles, avatar, lien de connexion). Admins du
// hub seulement. Les types suivent les entrées OpenAPI.

export type EntreeReglages = { cle: string; libelle: string; url: string };
export type GroupeReglages = { cle: string; libelle: string; entrees: EntreeReglages[] };
export type CadreReglages = { hub: { id: number; nom: string }; navigation: GroupeReglages[] };

export type Personne = {
  membership_id: number;
  user_id: number;
  nom: string;
  email: string;
  role: "admin" | "member";
  // C0: « Ses projets » (own) or « Tous les projets » (all).
  projects_access: ProjectsAccess;
  seul_admin: boolean;
  moi: boolean;
  avatar_url: string | null;
  vu: string;
  lentilles: string[];
};

export type ProjectsAccess = "own" | "all";
export type Lentille = { cle: string; libelle: string };
export type Projet = { id: number; nom: string };
// L'étape « dans quels projets ? » : `couleur` = le #hex du pôle du projet (la pastille de la v1).
export type ProjetAffectable = Projet & { couleur: string };

export type ReglagesPersonnes = CadreReglages & {
  personnes: Personne[];
  lentilles: Lentille[];
  projets: ProjetAffectable[];
  periode_calme: boolean;
};

export type PersonneCourte = { user_id: number; nom: string; email: string };
export type Groupe = { id: number; nom: string; handle: string; membres: PersonneCourte[]; projets: Projet[] };
export type ReglagesGroupes = CadreReglages & { groupes: Groupe[]; personnes: PersonneCourte[] };

const CLE = ["hub-reglages"] as const;

export function useReglagesPersonnes(enabled = true) {
  return useQuery({
    queryKey: [...CLE, "personnes"],
    queryFn: ({ signal }) => api<{ hub_reglages_personnes: ReglagesPersonnes }>("/my/hub/reglages/personnes", { signal }).then((r) => r.hub_reglages_personnes),
    enabled,
  });
}

export function useReglagesGroupes(enabled = true) {
  return useQuery({
    queryKey: [...CLE, "groupes"],
    queryFn: ({ signal }) => api<{ hub_reglages_groupes: ReglagesGroupes }>("/my/hub/reglages/groupes", { signal }).then((r) => r.hub_reglages_groupes),
    enabled,
  });
}

// Tout geste relit les deux écrans (un groupe montre les personnes du hub) et,
// pour un rôle ou une lentille, `me` (on peut toucher à ses propres droits).
function useEcriture<V, R>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: [...CLE] }), client.invalidateQueries({ queryKey: ["me"] })]),
  });
}

export const useChangerRole = () =>
  useEcriture<{ id: number; role: "admin" | "member" }, unknown>(({ id, role }) => api(`/hub_settings/people/${id}/role`, { method: "PATCH", body: { role } }));

// C0: the projects level of a person in this hub.
export const useSetProjectsAccess = () =>
  useEcriture<{ id: number; projectsAccess: ProjectsAccess }, unknown>(({ id, projectsAccess }) =>
    api(`/my/hub/reglages/personnes/${id}/projects_access`, { method: "PATCH", body: { projects_access: projectsAccess } }),
  );

export const useRetirerPersonne = () => useEcriture<number, unknown>((id) => api(`/hub_settings/people/${id}`, { method: "DELETE" }));

export const useBasculerLentille = () =>
  useEcriture<{ id: number; lentille: string; accorder: boolean }, unknown>(({ id, lentille, accorder }) =>
    accorder
      ? api(`/my/hub/reglages/personnes/${id}/lentilles`, { method: "POST", body: { lentille } })
      : api(`/my/hub/reglages/personnes/${id}/lentilles/${encodeURIComponent(lentille)}`, { method: "DELETE" }),
  );

export const usePoserAvatar = () =>
  useEcriture<{ id: number; signedId: string }, unknown>(({ id, signedId }) => api(`/my/hub/reglages/personnes/${id}/avatar`, { method: "PUT", body: { avatar: signedId } }));

export const useRetirerAvatar = () => useEcriture<number, unknown>((id) => api(`/hub_settings/people/${id}/avatar`, { method: "DELETE" }));

export function useLienConnexion() {
  return useMutation({
    mutationFn: (id: number) => api<{ envoye_a: string }>(`/my/hub/reglages/personnes/${id}/lien-connexion`, { method: "POST" }),
  });
}

export type Invite = { first_name: string; last_name: string; email_address: string };
export type ResultatInvitation = { invited: { id: number; name: string }[]; added: { id: number; name: string }[] };

export const useInviter = () =>
  useEcriture<{ invitees: Invite[]; role: "admin" | "member"; note: string }, ResultatInvitation>((v) => api("/hub_settings/people", { method: "POST", body: v }));

export const useAffecter = () =>
  useEcriture<{ user_ids: number[]; project_ids: number[] }, { user_ids: number[]; project_ids: number[] }>((v) =>
    api("/hub_settings/invitation_assignments", { method: "POST", body: v }),
  );

export const useCreerGroupe = () => useEcriture<string, { group: { id: number } }>((name) => api("/hub_settings/groups", { method: "POST", body: { name } }));

export const useRenommerGroupe = () =>
  useEcriture<{ id: number; name: string }, unknown>(({ id, name }) => api(`/hub_settings/groups/${id}`, { method: "PATCH", body: { name } }));

export const useSupprimerGroupe = () => useEcriture<number, unknown>((id) => api(`/hub_settings/groups/${id}`, { method: "DELETE" }));

export const useAjouterMembres = () =>
  useEcriture<{ id: number; user_ids: number[] }, { added: number[]; unknown: unknown[] }>(({ id, user_ids }) =>
    api(`/hub_settings/groups/${id}/members`, { method: "POST", body: { user_ids } }),
  );

export const useRetirerMembre = () =>
  useEcriture<{ id: number; userId: number }, unknown>(({ id, userId }) => api(`/hub_settings/groups/${id}/members/${userId}`, { method: "DELETE" }));

// ── C6 : l'organisation du hub ─────────────────────────────────────────────
// Lectures sous /my/hub/reglages ; écritures par l'API existante.

export type Regle = { id: number; taux: number; taux_pole: number; a_partir_du: string; retirable: boolean };
export type Pole = { id: number; cle: string | null; libelle: string; actif: boolean; regles: Regle[] };
export type ReglagesPoles = CadreReglages & { poles: Pole[] };

export type Outil = {
  cle: string;
  nom: string;
  nom_defaut: string;
  nom_personnalise: string | null;
  basculable: boolean;
  actif: boolean;
  projets: number | null;
  consequence: string | null;
};
export type ReglagesOutils = CadreReglages & { outils: Outil[] };

export type Categorie = { emoji: string | null; name: string };
export type ReglagesCategories = CadreReglages & { categories: Categorie[]; personnalisees: boolean; origine: Categorie[] };

export type LienUtile = { id: number; libelle: string; url: string; interne: boolean };
export type TypeReunion = {
  id: number;
  nom: string;
  description: string;
  appel_sujets: boolean;
  rappel_organisateurs: boolean;
  rappel_taches: boolean;
  reunions: number;
  page: string;
  liens: LienUtile[];
};
export type ReglagesTypesReunion = CadreReglages & { types: TypeReunion[] };

function lecture<T>(ecran: string, cle: string, enabled: boolean) {
  return {
    queryKey: [...CLE, ecran],
    queryFn: ({ signal }: { signal: AbortSignal }) => api<Record<string, T>>(`/my/hub/reglages/${ecran}`, { signal }).then((r) => r[cle] as T),
    enabled,
  };
}

// Les catégories des dépenses et des recettes (v1 `/hub_settings/finance_categories`).
export type CoteCategorie = "expense" | "revenue" | "both";
export type CategorieFinanciere = { id: number; libelle: string; cote: CoteCategorie; actif: boolean };
export type ReglagesCategoriesFinancieres = CadreReglages & { categories: CategorieFinanciere[]; cotes: CoteCategorie[] };

export const useReglagesCategoriesFinancieres = (enabled = true) =>
  useQuery(lecture<ReglagesCategoriesFinancieres>("categories-financieres", "hub_reglages_categories_financieres", enabled));
export const useCreerCategorieFinanciere = () =>
  useEcriture<{ label: string; kind: CoteCategorie }, unknown>((v) => api("/hub_settings/finance_categories", { method: "POST", body: v }));
export const useModifierCategorieFinanciere = () =>
  useEcriture<{ id: number; label?: string; kind?: CoteCategorie; enabled?: boolean }, unknown>(({ id, ...v }) =>
    api(`/hub_settings/finance_categories/${id}`, { method: "PATCH", body: v }),
  );

export const useReglagesPoles = (enabled = true) => useQuery(lecture<ReglagesPoles>("poles", "hub_reglages_poles", enabled));
export const useReglagesOutils = (enabled = true) => useQuery(lecture<ReglagesOutils>("outils", "hub_reglages_outils", enabled));
export const useReglagesCategories = (enabled = true) => useQuery(lecture<ReglagesCategories>("categories-messages", "hub_reglages_categories", enabled));
export const useReglagesTypesReunion = (enabled = true) => useQuery(lecture<ReglagesTypesReunion>("types-reunion", "hub_reglages_types_reunion", enabled));

export const useCreerPole = () => useEcriture<string, unknown>((label) => api("/hub_settings/poles", { method: "POST", body: { label } }));
export const useModifierPole = () =>
  useEcriture<{ id: number; label?: string; enabled?: boolean }, unknown>(({ id, ...v }) => api(`/hub_settings/poles/${id}`, { method: "PATCH", body: v }));
export const usePoserRegle = () =>
  useEcriture<{ poleId: number; rate_percent: number; effective_from: string }, unknown>(({ poleId, ...v }) =>
    api(`/hub_settings/poles/${poleId}/contribution_rules`, { method: "POST", body: v }),
  );
export const useRetirerRegle = () =>
  useEcriture<{ poleId: number; id: number }, unknown>(({ poleId, id }) => api(`/hub_settings/poles/${poleId}/contribution_rules/${id}`, { method: "DELETE" }));

export const useNommerOutil = () =>
  useEcriture<{ cle: string; name: string }, unknown>(({ cle, name }) => api(`/hub_settings/tools/${encodeURIComponent(cle)}`, { method: "PATCH", body: { name } }));
export const useBasculerOutil = () =>
  useEcriture<{ cle: string; enabled: boolean }, unknown>(({ cle, enabled }) =>
    api(`/hub_settings/tools/${encodeURIComponent(cle)}/toggle`, { method: "PATCH", body: { enabled } }),
  );

export const useEnregistrerCategories = () =>
  useEcriture<Categorie[], unknown>((categories) => api("/hub_settings/message_categories", { method: "PUT", body: { categories } }));
export const useCategoriesOrigine = () => useEcriture<void, unknown>(() => api("/hub_settings/message_categories", { method: "DELETE" }));

export type ChampsType = { name: string; description: string; topics_call_enabled: boolean; organizer_reminder_enabled: boolean; tasks_reminder_enabled: boolean };
export const useCreerType = () =>
  useEcriture<ChampsType, { meeting_type: { id: number } }>((meeting_type) => api("/meeting_types", { method: "POST", body: { meeting_type } }));
export const useModifierType = () =>
  useEcriture<{ id: number } & ChampsType, unknown>(({ id, ...meeting_type }) => api(`/meeting_types/${id}`, { method: "PATCH", body: { meeting_type } }));
export const useSupprimerType = () => useEcriture<number, unknown>((id) => api(`/meeting_types/${id}`, { method: "DELETE" }));
export const useAjouterLien = () =>
  useEcriture<{ typeId: number; label: string; url: string }, unknown>(({ typeId, label, url }) =>
    api(`/meeting_types/${typeId}/links`, { method: "POST", body: { link: { label, url } } }),
  );
export const useModifierLien = () =>
  useEcriture<{ typeId: number; id: number; label: string; url: string }, unknown>(({ typeId, id, label, url }) =>
    api(`/meeting_types/${typeId}/links/${id}`, { method: "PATCH", body: { link: { label, url } } }),
  );
export const useSupprimerLien = () =>
  useEcriture<{ typeId: number; id: number }, unknown>(({ typeId, id }) => api(`/meeting_types/${typeId}/links/${id}`, { method: "DELETE" }));
export const useDeplacerLien = () =>
  useEcriture<{ typeId: number; id: number; direction: "up" | "down" }, unknown>(({ typeId, id, direction }) =>
    api(`/meeting_types/${typeId}/links/${id}/move`, { method: "PATCH", body: { direction } }),
  );

// C6 (partie B) : Projets du hub, Modèles de projet, Modèles de liste.
// C0: « Admin du projet » (admin) or « Membre » (member).
export type ProjectRole = "admin" | "member";
export type MembreProjet = { id: number; nom: string; role: ProjectRole };
export type ProjetHub = {
  id: number;
  nom: string;
  page: string;
  reglages_url: string;
  pole: string | null;
  acces: "all_access" | "invite_only";
  membres: MembreProjet[];
  nova_watch: boolean;
  suivi_temps: boolean;
  mis_en_avant: boolean | null;
  archivable: boolean;
};
export type ProjetArchive = { id: number; nom: string; page: string; pole: string | null };
export type ReglagesProjets = CadreReglages & { ouverts: ProjetHub[]; invitation: ProjetHub[]; archives: ProjetArchive[] };

export type ModeleProjet = { id: number; nom: string; page: string; outils: string[] };
export type ReglagesModeles = CadreReglages & { modeles: ModeleProjet[]; archives: ModeleProjet[] };

export type ModeleListe = { id: number; nom: string; description: string; taches: number; lignes: string };
export type ReglagesModelesListes = CadreReglages & { modeles: ModeleListe[] };

export const useReglagesProjets = (enabled = true) => useQuery(lecture<ReglagesProjets>("projets", "hub_reglages_projets", enabled));
export const useReglagesModeles = (enabled = true) => useQuery(lecture<ReglagesModeles>("modeles", "hub_reglages_modeles", enabled));
export const useReglagesModelesListes = (enabled = true) => useQuery(lecture<ReglagesModelesListes>("modeles-listes", "hub_reglages_modeles_listes", enabled));

export type ReglageProjet = { access?: "all_access" | "invite_only"; time_tracking_enabled?: boolean; featured?: boolean; nova_watch?: boolean };
// C0: a member's role in a project of the hub.
export const useSetProjectRole = () =>
  useEcriture<{ projectId: number; userId: number; role: ProjectRole }, unknown>(({ projectId, userId, role }) =>
    api(`/my/hub/reglages/projets/${projectId}/members/${userId}/role`, { method: "PATCH", body: { role } }),
  );

export const useReglerProjet = () =>
  useEcriture<{ id: number } & ReglageProjet, unknown>(({ id, ...project }) => api(`/hub_settings/projects/${id}`, { method: "PATCH", body: { project } }));
export const useArchiverProjet = () => useEcriture<number, unknown>((id) => api(`/hub_settings/projects/${id}/archive`, { method: "POST" }));
export const useDesarchiverProjet = () => useEcriture<number, unknown>((id) => api(`/hub_settings/projects/${id}/unarchive`, { method: "POST" }));

export const useCreerModele = () => useEcriture<string, { template: { id: number } }>((name) => api("/hub_settings/templates", { method: "POST", body: { name } }));
export const useRenommerModele = () =>
  useEcriture<{ id: number; name: string }, unknown>(({ id, name }) => api(`/hub_settings/templates/${id}`, { method: "PATCH", body: { name } }));

// La page d'un modèle (GET /hub_settings/templates/:id) : sa description, ses outils, ses listes de
// tâches et leurs tâches. Un modèle n'est pas un projet : il n'a que cette porte.
export type TacheDuModele = { id: number; title: string };
export type ListeDuModele = { id: number; title: string; todos: TacheDuModele[] };
export type PageModele = {
  id: number;
  name: string;
  status: "active" | "archived" | string;
  tools: { kind: string; name: string }[];
  description_html: string;
  description_editable: boolean;
  description_source_html: string | null;
  todoset_id: number | null;
  listes: ListeDuModele[];
};
export const useModele = (id: number, enabled = true) =>
  useQuery({
    queryKey: [...CLE, "modele", id],
    queryFn: ({ signal }) => api<{ template: PageModele }>(`/hub_settings/templates/${id}`, { signal }).then((r) => r.template),
    enabled,
  });
export const useModifierModele = () =>
  useEcriture<{ id: number; name?: string; description?: string }, unknown>(({ id, ...body }) => api(`/hub_settings/templates/${id}`, { method: "PATCH", body }));
export const useAjouterListeAuModele = () =>
  useEcriture<{ todosetId: number; title: string }, unknown>(({ todosetId, title }) =>
    api(`/todosets/${todosetId}/todolists`, { method: "POST", body: { title } }),
  );
export const useAjouterTacheAuModele = () =>
  useEcriture<{ listeId: number; title: string }, unknown>(({ listeId, title }) => api(`/todolists/${listeId}/todos`, { method: "POST", body: { title } }));

export const useDupliquerModele = () =>
  useEcriture<number, { template: { id: number } }>((id) => api(`/hub_settings/templates/${id}/duplicate`, { method: "POST" }));
export const useArchiverModele = () => useEcriture<number, unknown>((id) => api(`/hub_settings/templates/${id}/archive`, { method: "POST" }));
export const useRestaurerModele = () => useEcriture<number, unknown>((id) => api(`/hub_settings/templates/${id}/restore`, { method: "POST" }));
export const useJeterModele = () => useEcriture<number, unknown>((id) => api(`/hub_settings/templates/${id}`, { method: "DELETE" }));
export const useProjetDepuisModele = () =>
  useEcriture<{ template_id: number; name: string }, { project: { id: number } }>((body) => api("/projects/from_template", { method: "POST", body }));

export type ChampsModeleListe = { name: string; description: string; items: string };
export const useCreerModeleListe = () =>
  useEcriture<ChampsModeleListe, { todolist_template: { id: number } }>(({ items, ...todolist_template }) =>
    api("/hub_settings/todolist_templates", { method: "POST", body: { todolist_template, items } }),
  );
export const useModifierModeleListe = () =>
  useEcriture<{ id: number } & ChampsModeleListe, unknown>(({ id, items, ...todolist_template }) =>
    api(`/hub_settings/todolist_templates/${id}`, { method: "PATCH", body: { todolist_template, items } }),
  );
export const useSupprimerModeleListe = () => useEcriture<number, unknown>((id) => api(`/hub_settings/todolist_templates/${id}`, { method: "DELETE" }));

// C8: the members' space. Every Semos amount and label comes formatted by the
// server (`Semos.amount`, the v1 translations): the screen never formats one.
export type SemosOutlet = {
  id: number;
  pole_id: number;
  title: string;
  description: string;
  price_cents: number;
  price_label: string;
  price_text: string;
  promo_amount_cents: number | null;
  promo_amount_text: string | null;
  member_yearly_cap: number | null;
  pole_wide_cap: boolean;
  stock: number | null;
  cap_label: string;
  stock_label: string;
  available_from: string | null;
  available_until: string | null;
  active: boolean;
  sale: "on_sale" | "out_of_window" | "off_sale";
  sale_label: string;
  training_type_id: number | null;
  training_type: string | null;
};
export type SemosRedemption = {
  id: number;
  code: string;
  status: "pending" | "honored" | "cancelled";
  quantity: number;
  title: string;
  pole: string;
  member: string;
  created_on: string;
  amount_cents: number;
  amount_label: string;
  cancel_confirm: string | null;
  closed_label: string | null;
};
export type SemosOutletsSettings = CadreReglages & {
  open: boolean;
  poles: { id: number; label: string }[];
  training_types: { id: number; name: string }[];
  catalogue: { pole: { id: number; label: string }; outlets: SemosOutlet[] }[];
  pending: SemosRedemption[];
  closed: SemosRedemption[];
};
// What the outlet form sends: amounts as TYPED TEXT (price in Semos, promo in
// euros), read by the server with the same rule as v1 (`Semos.cents_from_text`).
export type SemosOutletFields = {
  title: string;
  description: string;
  price: string;
  stock: string;
  member_yearly_cap: string;
  pole_wide_cap: boolean;
  available_from: string;
  available_until: string;
  training_type_id: string;
  promo_amount: string;
  active: boolean;
};

export const useSemosOutletsSettings = (enabled = true) =>
  useQuery(lecture<SemosOutletsSettings>("semos-outlets", "hub_reglages_semos_outlets", enabled));
export const useCreateSemosOutlet = () =>
  useEcriture<SemosOutletFields & { pole_id: number }, { semos_outlet: { id: number } }>((semos_outlet) =>
    api("/hub_settings/semos_outlets", { method: "POST", body: { semos_outlet } }),
  );
export const useUpdateSemosOutlet = () =>
  useEcriture<SemosOutletFields & { id: number }, unknown>(({ id, ...semos_outlet }) =>
    api(`/hub_settings/semos_outlets/${id}`, { method: "PATCH", body: { semos_outlet } }),
  );
export const useSeedSemosOutlets = () =>
  useEcriture<void, { semos_outlets: unknown[] }>(() => api("/hub_settings/semos_outlets/seed_ratified", { method: "POST" }));
export const useHonorRedemption = () =>
  useEcriture<number, unknown>((id) => api(`/hub_settings/semos_redemptions/${id}/honor`, { method: "PATCH" }));
export const useCancelRedemption = () =>
  useEcriture<number, unknown>((id) => api(`/hub_settings/semos_redemptions/${id}/cancel`, { method: "PATCH" }));

export type MemberCandidate = { id: number; name: string; email: string };
export type MarketplaceSettings = CadreReglages & {
  candidates: MemberCandidate[];
  moderator_ids: number[];
  monthly_reward_cap: number;
  pending_rewards: number;
  pending_rewards_label: string | null;
};
export const useMarketplaceSettings = (enabled = true) =>
  useQuery(lecture<MarketplaceSettings>("marketplace", "hub_reglages_marketplace", enabled));
export const useUpdateMarketplace = () =>
  useEcriture<{ moderator_ids: number[]; monthly_reward_cap: string }, unknown>((body) =>
    api("/hub_settings/marketplace", { method: "PATCH", body }),
  );

// C8 (part B): the carnets.
export type NotebookPdf = { filename: string; byte_size: number; size_label: string; download_url: string };
export type Notebook = {
  id: number;
  title: string;
  description: string;
  description_text: string;
  published: boolean;
  state_label: string;
  author_ids: number[];
  authors_label: string;
  proposed_label: string | null;
  pdf: NotebookPdf | null;
  stage_label?: string;
  workshop_url?: string;
  stats_label?: string | null;
  decline_note?: string;
};
export type NotebooksSettings = CadreReglages & {
  candidates: MemberCandidate[];
  open_requests: number;
  proposals: Notebook[];
  carnets: Notebook[];
  declined: Notebook[];
};
export type NotebookFields = { title: string; description: string; author_ids: number[]; pdf?: string; published?: boolean };
export type NotebookReader = { member_id: number; name: string; opens: number; last_read_at: string };

export const useNotebooksSettings = (enabled = true) => useQuery(lecture<NotebooksSettings>("notebooks", "hub_reglages_notebooks", enabled));
export function useNotebookReaders(id: number, enabled: boolean) {
  return useQuery({
    queryKey: [...CLE, "notebooks", id, "readers"],
    queryFn: ({ signal }) => api<{ carnet: { readers: NotebookReader[] } }>(`/hub_settings/notebooks/${id}`, { signal }).then((r) => r.carnet.readers),
    enabled,
  });
}
export const useCreateNotebook = () =>
  useEcriture<NotebookFields, { carnet: { id: number } }>((carnet) => api("/hub_settings/notebooks", { method: "POST", body: { carnet } }));
export const useUpdateNotebook = () =>
  useEcriture<NotebookFields & { id: number }, unknown>(({ id, ...carnet }) => api(`/hub_settings/notebooks/${id}`, { method: "PATCH", body: { carnet } }));
export const usePublishNotebook = () =>
  useEcriture<{ id: number; publish: boolean }, unknown>(({ id, publish }) =>
    api(`/hub_settings/notebooks/${id}/${publish ? "publish" : "unpublish"}`, { method: "PATCH" }),
  );
export const useDeleteNotebook = () => useEcriture<number, unknown>((id) => api(`/hub_settings/notebooks/${id}`, { method: "DELETE" }));

export type NotebookTeamSettings = CadreReglages & { candidates: MemberCandidate[]; reviewer_ids: number[]; designer_ids: number[] };
export const useNotebookTeamSettings = (enabled = true) =>
  useQuery(lecture<NotebookTeamSettings>("notebook-team", "hub_reglages_notebook_team", enabled));
export const useUpdateNotebookTeam = () =>
  useEcriture<{ reviewer_ids: number[]; designer_ids: number[] }, unknown>((body) => api("/hub_settings/notebook_team", { method: "PATCH", body }));

export type NotebookRequest = { id: number; title: string; votes: number; votes_label: string; asked_label: string; description_text: string };
export type NotebookRequestsSettings = CadreReglages & {
  open: NotebookRequest[];
  resolved: { id: number; title: string; state_label: string }[];
  published_carnets: { id: number; title: string }[];
};
export const useNotebookRequestsSettings = (enabled = true) =>
  useQuery(lecture<NotebookRequestsSettings>("notebook-requests", "hub_reglages_notebook_requests", enabled));
export const useNotebookRequestAction = () =>
  useEcriture<{ id: number; action: "fulfill" | "close" | "reopen" | "delete"; carnet_id?: number }, unknown>(({ id, action, carnet_id }) =>
    action === "delete"
      ? api(`/hub_settings/notebook_requests/${id}`, { method: "DELETE" })
      : api(`/hub_settings/notebook_requests/${id}/${action}`, { method: "PATCH", body: carnet_id ? { carnet_id } : undefined }),
  );
