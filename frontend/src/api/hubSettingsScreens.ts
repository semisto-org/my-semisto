import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// Les Réglages du hub (C5) : la lecture de chaque écran (GET /my/hub/settings/…)
// et ses gestes. Ceux qui existaient déjà passent par /hub_settings (rôle,
// retirer, inviter, « dans quels projets ? », retirer l'avatar, groupes) ; les
// autres par /my/hub/settings (lentilles, avatar, lien de connexion). Admins du
// hub seulement. Les types suivent les entrées OpenAPI.

export type SettingsEntry = { cle: string; libelle: string; url: string };
export type SettingsGroup = { cle: string; libelle: string; entrees: SettingsEntry[] };
export type SettingsFrame = { hub: { id: number; nom: string }; navigation: SettingsGroup[] };

export type Person = {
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
export type Lens = { cle: string; libelle: string };
export type Project = { id: number; nom: string };
// L'étape « dans quels projets ? » : `couleur` = le #hex du pôle du projet (la pastille de la v1).
export type AllocatableProject = Project & { couleur: string };

export type PeopleSettings = SettingsFrame & {
  personnes: Person[];
  lentilles: Lens[];
  projets: AllocatableProject[];
  periode_calme: boolean;
};

export type ShortPerson = { user_id: number; nom: string; email: string };
export type Group = { id: number; nom: string; handle: string; membres: ShortPerson[]; projets: Project[] };
export type GroupSettings = SettingsFrame & { groupes: Group[]; personnes: ShortPerson[] };

const KEY = ["hub-reglages"] as const;

export function usePeopleSettings(enabled = true) {
  return useQuery({
    queryKey: [...KEY, "personnes"],
    queryFn: ({ signal }) => api<{ hub_reglages_personnes: PeopleSettings }>("/my/hub/settings/people", { signal }).then((r) => r.hub_reglages_personnes),
    enabled,
  });
}

export function useGroupSettings(enabled = true) {
  return useQuery({
    queryKey: [...KEY, "groupes"],
    queryFn: ({ signal }) => api<{ hub_reglages_groupes: GroupSettings }>("/my/hub/settings/groups", { signal }).then((r) => r.hub_reglages_groupes),
    enabled,
  });
}

// Tout geste relit les deux écrans (un groupe montre les personnes du hub) et,
// pour un rôle ou une lentille, `me` (on peut toucher à ses propres droits).
function useWriting<V, R>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSuccess: () => Promise.all([client.invalidateQueries({ queryKey: [...KEY] }), client.invalidateQueries({ queryKey: ["me"] })]),
  });
}

export const useChangeRole = () =>
  useWriting<{ id: number; role: "admin" | "member" }, unknown>(({ id, role }) => api(`/hub_settings/people/${id}/role`, { method: "PATCH", body: { role } }));

// C0: the projects level of a person in this hub.
export const useSetProjectsAccess = () =>
  useWriting<{ id: number; projectsAccess: ProjectsAccess }, unknown>(({ id, projectsAccess }) =>
    api(`/my/hub/settings/people/${id}/projects_access`, { method: "PATCH", body: { projects_access: projectsAccess } }),
  );

export const useRemovePerson = () => useWriting<number, unknown>((id) => api(`/hub_settings/people/${id}`, { method: "DELETE" }));

export const useToggleLens = () =>
  useWriting<{ id: number; lentille: string; accorder: boolean }, unknown>(({ id, lentille: lens, accorder: grant }) =>
    grant
      ? api(`/my/hub/settings/people/${id}/lenses`, { method: "POST", body: { lentille: lens } })
      : api(`/my/hub/settings/people/${id}/lenses/${encodeURIComponent(lens)}`, { method: "DELETE" }),
  );

export const useSetAvatar = () =>
  useWriting<{ id: number; signedId: string }, unknown>(({ id, signedId }) => api(`/my/hub/settings/people/${id}/avatar`, { method: "PUT", body: { avatar: signedId } }));

export const useRemoveAvatar = () => useWriting<number, unknown>((id) => api(`/hub_settings/people/${id}/avatar`, { method: "DELETE" }));

export function useConnectionLink() {
  return useMutation({
    mutationFn: (id: number) => api<{ envoye_a: string }>(`/my/hub/settings/people/${id}/login-link`, { method: "POST" }),
  });
}

export type Guest = { first_name: string; last_name: string; email_address: string };
export type InvitationResult = { invited: { id: number; name: string }[]; added: { id: number; name: string }[] };

export const useInvite = () =>
  useWriting<{ invitees: Guest[]; role: "admin" | "member"; note: string }, InvitationResult>((v) => api("/hub_settings/people", { method: "POST", body: v }));

export const useAllocate = () =>
  useWriting<{ user_ids: number[]; project_ids: number[] }, { user_ids: number[]; project_ids: number[] }>((v) =>
    api("/hub_settings/invitation_assignments", { method: "POST", body: v }),
  );

export const useCreateGroup = () => useWriting<string, { group: { id: number } }>((name) => api("/hub_settings/groups", { method: "POST", body: { name } }));

export const useRenameGroup = () =>
  useWriting<{ id: number; name: string }, unknown>(({ id, name }) => api(`/hub_settings/groups/${id}`, { method: "PATCH", body: { name } }));

export const useDeleteGroup = () => useWriting<number, unknown>((id) => api(`/hub_settings/groups/${id}`, { method: "DELETE" }));

export const useAddMembers = () =>
  useWriting<{ id: number; user_ids: number[] }, { added: number[]; unknown: unknown[] }>(({ id, user_ids }) =>
    api(`/hub_settings/groups/${id}/members`, { method: "POST", body: { user_ids } }),
  );

export const useRemoveMember = () =>
  useWriting<{ id: number; userId: number }, unknown>(({ id, userId }) => api(`/hub_settings/groups/${id}/members/${userId}`, { method: "DELETE" }));

// ── C6 : l'organisation du hub ─────────────────────────────────────────────
// Lectures sous /my/hub/settings ; écritures par l'API existante.

export type Rule = { id: number; taux: number; taux_pole: number; a_partir_du: string; retirable: boolean };
export type Pole = { id: number; cle: string | null; libelle: string; actif: boolean; regles: Rule[] };
export type PoleSettings = SettingsFrame & { poles: Pole[] };

export type Tool = {
  cle: string;
  nom: string;
  nom_defaut: string;
  nom_personnalise: string | null;
  basculable: boolean;
  actif: boolean;
  projets: number | null;
  consequence: string | null;
};
export type ToolSettings = SettingsFrame & { outils: Tool[] };

export type Category = { emoji: string | null; name: string };
export type CategorySettings = SettingsFrame & { categories: Category[]; personnalisees: boolean; origine: Category[] };

export type UsefulLink = { id: number; libelle: string; url: string; interne: boolean };
export type MeetingType = {
  id: number;
  nom: string;
  description: string;
  appel_sujets: boolean;
  rappel_organisateurs: boolean;
  rappel_taches: boolean;
  reunions: number;
  page: string;
  liens: UsefulLink[];
};
export type MeetingTypeSettings = SettingsFrame & { types: MeetingType[] };

function reading<T>(screen: string, key: string, enabled: boolean) {
  return {
    queryKey: [...KEY, screen],
    queryFn: ({ signal }: { signal: AbortSignal }) => api<Record<string, T>>(`/my/hub/settings/${screen}`, { signal }).then((r) => r[key] as T),
    enabled,
  };
}

// Les catégories des dépenses et des recettes (v1 `/hub_settings/finance_categories`).
export type CategorySide = "expense" | "revenue" | "both";
export type FinancialCategory = { id: number; libelle: string; cote: CategorySide; actif: boolean };
export type FinancialCategorySettings = SettingsFrame & { categories: FinancialCategory[]; cotes: CategorySide[] };

export const useFinancialCategorySettings = (enabled = true) =>
  useQuery(reading<FinancialCategorySettings>("finance-categories", "hub_reglages_categories_financieres", enabled));
export const useCreateFinancialCategory = () =>
  useWriting<{ label: string; kind: CategorySide }, unknown>((v) => api("/hub_settings/finance_categories", { method: "POST", body: v }));
export const useEditFinancialCategory = () =>
  useWriting<{ id: number; label?: string; kind?: CategorySide; enabled?: boolean }, unknown>(({ id, ...v }) =>
    api(`/hub_settings/finance_categories/${id}`, { method: "PATCH", body: v }),
  );

export const usePoleSettings = (enabled = true) => useQuery(reading<PoleSettings>("poles", "hub_reglages_poles", enabled));
export const useToolSettings = (enabled = true) => useQuery(reading<ToolSettings>("tools", "hub_reglages_outils", enabled));
export const useCategorySettings = (enabled = true) => useQuery(reading<CategorySettings>("message-categories", "hub_reglages_categories", enabled));
export const useMeetingTypeSettings = (enabled = true) => useQuery(reading<MeetingTypeSettings>("meeting-types", "hub_reglages_types_reunion", enabled));

export const useCreatePole = () => useWriting<string, unknown>((label) => api("/hub_settings/poles", { method: "POST", body: { label } }));
export const useEditPole = () =>
  useWriting<{ id: number; label?: string; enabled?: boolean }, unknown>(({ id, ...v }) => api(`/hub_settings/poles/${id}`, { method: "PATCH", body: v }));
export const useSetRule = () =>
  useWriting<{ poleId: number; rate_percent: number; effective_from: string }, unknown>(({ poleId, ...v }) =>
    api(`/hub_settings/poles/${poleId}/contribution_rules`, { method: "POST", body: v }),
  );
export const useRemoveRule = () =>
  useWriting<{ poleId: number; id: number }, unknown>(({ poleId, id }) => api(`/hub_settings/poles/${poleId}/contribution_rules/${id}`, { method: "DELETE" }));

export const useNameTool = () =>
  useWriting<{ cle: string; name: string }, unknown>(({ cle: key, name }) => api(`/hub_settings/tools/${encodeURIComponent(key)}`, { method: "PATCH", body: { name } }));
export const useToggleTool = () =>
  useWriting<{ cle: string; enabled: boolean }, unknown>(({ cle: key, enabled }) =>
    api(`/hub_settings/tools/${encodeURIComponent(key)}/toggle`, { method: "PATCH", body: { enabled } }),
  );

export const useSaveCategories = () =>
  useWriting<Category[], unknown>((categories) => api("/hub_settings/message_categories", { method: "PUT", body: { categories } }));
export const useCategoriesOrigin = () => useWriting<void, unknown>(() => api("/hub_settings/message_categories", { method: "DELETE" }));

export type FieldsType = { name: string; description: string; topics_call_enabled: boolean; organizer_reminder_enabled: boolean; tasks_reminder_enabled: boolean };
export const useCreateType = () =>
  useWriting<FieldsType, { meeting_type: { id: number } }>((meeting_type) => api("/meeting_types", { method: "POST", body: { meeting_type } }));
export const useEditType = () =>
  useWriting<{ id: number } & FieldsType, unknown>(({ id, ...meeting_type }) => api(`/meeting_types/${id}`, { method: "PATCH", body: { meeting_type } }));
export const useDeleteType = () => useWriting<number, unknown>((id) => api(`/meeting_types/${id}`, { method: "DELETE" }));
export const useAddLink = () =>
  useWriting<{ typeId: number; label: string; url: string }, unknown>(({ typeId, label, url }) =>
    api(`/meeting_types/${typeId}/links`, { method: "POST", body: { link: { label, url } } }),
  );
export const useEditLink = () =>
  useWriting<{ typeId: number; id: number; label: string; url: string }, unknown>(({ typeId, id, label, url }) =>
    api(`/meeting_types/${typeId}/links/${id}`, { method: "PATCH", body: { link: { label, url } } }),
  );
export const useDeleteLink = () =>
  useWriting<{ typeId: number; id: number }, unknown>(({ typeId, id }) => api(`/meeting_types/${typeId}/links/${id}`, { method: "DELETE" }));
export const useMoveLink = () =>
  useWriting<{ typeId: number; id: number; direction: "up" | "down" }, unknown>(({ typeId, id, direction }) =>
    api(`/meeting_types/${typeId}/links/${id}/move`, { method: "PATCH", body: { direction } }),
  );

// C6 (partie B) : Projets du hub, Modèles de projet, Modèles de liste.
// C0: « Admin du projet » (admin) or « Membre » (member).
export type ProjectRole = "admin" | "member";
export type ProjectMember = { id: number; nom: string; role: ProjectRole };
export type HubProject = {
  id: number;
  nom: string;
  page: string;
  reglages_url: string;
  pole: string | null;
  acces: "all_access" | "invite_only";
  membres: ProjectMember[];
  nova_watch: boolean;
  suivi_temps: boolean;
  mis_en_avant: boolean | null;
  archivable: boolean;
};
export type ArchiveProject = { id: number; nom: string; page: string; pole: string | null };
export type ProjectSettings = SettingsFrame & { ouverts: HubProject[]; invitation: HubProject[]; archives: ArchiveProject[] };

export type ProjectTemplate = { id: number; nom: string; page: string; outils: string[] };
export type TemplateSettings = SettingsFrame & { modeles: ProjectTemplate[]; archives: ProjectTemplate[] };

export type ListTemplate = { id: number; nom: string; description: string; taches: number; lignes: string };
export type ListTemplateSettings = SettingsFrame & { modeles: ListTemplate[] };

export const useProjectSettings = (enabled = true) => useQuery(reading<ProjectSettings>("projects", "hub_reglages_projets", enabled));
export const useTemplateSettings = (enabled = true) => useQuery(reading<TemplateSettings>("templates", "hub_reglages_modeles", enabled));
export const useListTemplateSettings = (enabled = true) => useQuery(reading<ListTemplateSettings>("list-templates", "hub_reglages_modeles_listes", enabled));

export type ProjectSetting = { access?: "all_access" | "invite_only"; time_tracking_enabled?: boolean; featured?: boolean; nova_watch?: boolean };
// C0: a member's role in a project of the hub.
export const useSetProjectRole = () =>
  useWriting<{ projectId: number; userId: number; role: ProjectRole }, unknown>(({ projectId, userId, role }) =>
    api(`/my/hub/settings/projects/${projectId}/members/${userId}/role`, { method: "PATCH", body: { role } }),
  );

export const useSettleProject = () =>
  useWriting<{ id: number } & ProjectSetting, unknown>(({ id, ...project }) => api(`/hub_settings/projects/${id}`, { method: "PATCH", body: { project } }));
export const useArchiveProject = () => useWriting<number, unknown>((id) => api(`/hub_settings/projects/${id}/archive`, { method: "POST" }));
export const useUnarchiveProject = () => useWriting<number, unknown>((id) => api(`/hub_settings/projects/${id}/unarchive`, { method: "POST" }));

export const useCreateTemplate = () => useWriting<string, { template: { id: number } }>((name) => api("/hub_settings/templates", { method: "POST", body: { name } }));
export const useRenameTemplate = () =>
  useWriting<{ id: number; name: string }, unknown>(({ id, name }) => api(`/hub_settings/templates/${id}`, { method: "PATCH", body: { name } }));

// La page d'un modèle (GET /hub_settings/templates/:id) : sa description, ses outils, ses listes de
// tâches et leurs tâches. Un modèle n'est pas un projet : il n'a que cette porte.
export type TemplateTask = { id: number; title: string };
export type TemplateList = { id: number; title: string; todos: TemplateTask[] };
export type TemplatePage = {
  id: number;
  name: string;
  status: "active" | "archived" | string;
  tools: { kind: string; name: string }[];
  description_html: string;
  description_editable: boolean;
  description_source_html: string | null;
  todoset_id: number | null;
  listes: TemplateList[];
};
export const useTemplate = (id: number, enabled = true) =>
  useQuery({
    queryKey: [...KEY, "modele", id],
    queryFn: ({ signal }) => api<{ template: TemplatePage }>(`/hub_settings/templates/${id}`, { signal }).then((r) => r.template),
    enabled,
  });
export const useEditTemplate = () =>
  useWriting<{ id: number; name?: string; description?: string }, unknown>(({ id, ...body }) => api(`/hub_settings/templates/${id}`, { method: "PATCH", body }));
export const useAddListToTemplate = () =>
  useWriting<{ todosetId: number; title: string }, unknown>(({ todosetId, title }) =>
    api(`/todosets/${todosetId}/todolists`, { method: "POST", body: { title } }),
  );
export const useAddTaskToTemplate = () =>
  useWriting<{ listeId: number; title: string }, unknown>(({ listeId: listId, title }) => api(`/todolists/${listId}/todos`, { method: "POST", body: { title } }));

export const useDuplicateTemplate = () =>
  useWriting<number, { template: { id: number } }>((id) => api(`/hub_settings/templates/${id}/duplicate`, { method: "POST" }));
export const useArchiveTemplate = () => useWriting<number, unknown>((id) => api(`/hub_settings/templates/${id}/archive`, { method: "POST" }));
export const useRestoreTemplate = () => useWriting<number, unknown>((id) => api(`/hub_settings/templates/${id}/restore`, { method: "POST" }));
export const useDiscardTemplate = () => useWriting<number, unknown>((id) => api(`/hub_settings/templates/${id}`, { method: "DELETE" }));
export const useProjectFromTemplate = () =>
  useWriting<{ template_id: number; name: string }, { project: { id: number } }>((body) => api("/projects/from_template", { method: "POST", body }));

export type ListTemplateFields = { name: string; description: string; items: string };
export const useCreateListTemplate = () =>
  useWriting<ListTemplateFields, { todolist_template: { id: number } }>(({ items, ...todolist_template }) =>
    api("/hub_settings/todolist_templates", { method: "POST", body: { todolist_template, items } }),
  );
export const useEditListTemplate = () =>
  useWriting<{ id: number } & ListTemplateFields, unknown>(({ id, items, ...todolist_template }) =>
    api(`/hub_settings/todolist_templates/${id}`, { method: "PATCH", body: { todolist_template, items } }),
  );
export const useDeleteListTemplate = () => useWriting<number, unknown>((id) => api(`/hub_settings/todolist_templates/${id}`, { method: "DELETE" }));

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
export type SemosOutletsSettings = SettingsFrame & {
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
  useQuery(reading<SemosOutletsSettings>("semos-outlets", "hub_reglages_semos_outlets", enabled));
export const useCreateSemosOutlet = () =>
  useWriting<SemosOutletFields & { pole_id: number }, { semos_outlet: { id: number } }>((semos_outlet) =>
    api("/hub_settings/semos_outlets", { method: "POST", body: { semos_outlet } }),
  );
export const useUpdateSemosOutlet = () =>
  useWriting<SemosOutletFields & { id: number }, unknown>(({ id, ...semos_outlet }) =>
    api(`/hub_settings/semos_outlets/${id}`, { method: "PATCH", body: { semos_outlet } }),
  );
export const useSeedSemosOutlets = () =>
  useWriting<void, { semos_outlets: unknown[] }>(() => api("/hub_settings/semos_outlets/seed_ratified", { method: "POST" }));
export const useHonorRedemption = () =>
  useWriting<number, unknown>((id) => api(`/hub_settings/semos_redemptions/${id}/honor`, { method: "PATCH" }));
export const useCancelRedemption = () =>
  useWriting<number, unknown>((id) => api(`/hub_settings/semos_redemptions/${id}/cancel`, { method: "PATCH" }));

export type MemberCandidate = { id: number; name: string; email: string };
export type MarketplaceSettings = SettingsFrame & {
  candidates: MemberCandidate[];
  moderator_ids: number[];
  monthly_reward_cap: number;
  pending_rewards: number;
  pending_rewards_label: string | null;
};
export const useMarketplaceSettings = (enabled = true) =>
  useQuery(reading<MarketplaceSettings>("marketplace", "hub_reglages_marketplace", enabled));
export const useUpdateMarketplace = () =>
  useWriting<{ moderator_ids: number[]; monthly_reward_cap: string }, unknown>((body) =>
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
export type NotebooksSettings = SettingsFrame & {
  candidates: MemberCandidate[];
  open_requests: number;
  proposals: Notebook[];
  carnets: Notebook[];
  declined: Notebook[];
};
export type NotebookFields = { title: string; description: string; author_ids: number[]; pdf?: string; published?: boolean };
export type NotebookReader = { member_id: number; name: string; opens: number; last_read_at: string };

export const useNotebooksSettings = (enabled = true) => useQuery(reading<NotebooksSettings>("notebooks", "hub_reglages_notebooks", enabled));
export function useNotebookReaders(id: number, enabled: boolean) {
  return useQuery({
    queryKey: [...KEY, "notebooks", id, "readers"],
    queryFn: ({ signal }) => api<{ carnet: { readers: NotebookReader[] } }>(`/hub_settings/notebooks/${id}`, { signal }).then((r) => r.carnet.readers),
    enabled,
  });
}
export const useCreateNotebook = () =>
  useWriting<NotebookFields, { carnet: { id: number } }>((notebook) => api("/hub_settings/notebooks", { method: "POST", body: { carnet: notebook } }));
export const useUpdateNotebook = () =>
  useWriting<NotebookFields & { id: number }, unknown>(({ id, ...notebook }) => api(`/hub_settings/notebooks/${id}`, { method: "PATCH", body: { carnet: notebook } }));
export const usePublishNotebook = () =>
  useWriting<{ id: number; publish: boolean }, unknown>(({ id, publish }) =>
    api(`/hub_settings/notebooks/${id}/${publish ? "publish" : "unpublish"}`, { method: "PATCH" }),
  );
export const useDeleteNotebook = () => useWriting<number, unknown>((id) => api(`/hub_settings/notebooks/${id}`, { method: "DELETE" }));

export type NotebookTeamSettings = SettingsFrame & { candidates: MemberCandidate[]; reviewer_ids: number[]; designer_ids: number[] };
export const useNotebookTeamSettings = (enabled = true) =>
  useQuery(reading<NotebookTeamSettings>("notebook-team", "hub_reglages_notebook_team", enabled));
export const useUpdateNotebookTeam = () =>
  useWriting<{ reviewer_ids: number[]; designer_ids: number[] }, unknown>((body) => api("/hub_settings/notebook_team", { method: "PATCH", body }));

export type NotebookRequest = { id: number; title: string; votes: number; votes_label: string; asked_label: string; description_text: string };
export type NotebookRequestsSettings = SettingsFrame & {
  open: NotebookRequest[];
  resolved: { id: number; title: string; state_label: string }[];
  published_carnets: { id: number; title: string }[];
};
export const useNotebookRequestsSettings = (enabled = true) =>
  useQuery(reading<NotebookRequestsSettings>("notebook-requests", "hub_reglages_notebook_requests", enabled));
export const useNotebookRequestAction = () =>
  useWriting<{ id: number; action: "fulfill" | "close" | "reopen" | "delete"; carnet_id?: number }, unknown>(({ id, action, carnet_id: notebook_id }) =>
    action === "delete"
      ? api(`/hub_settings/notebook_requests/${id}`, { method: "DELETE" })
      : api(`/hub_settings/notebook_requests/${id}/${action}`, { method: "PATCH", body: notebook_id ? { carnet_id: notebook_id } : undefined }),
  );
