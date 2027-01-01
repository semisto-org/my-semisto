import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Columns, Option } from "./administration";

// Les Membres de l'ASBL (GET /my/administration/members et /membres/:id),
// réservés à la lentille `administratio`, comme l'écran v1. Les gestes de la
// fiche passent par /administratio/members/:id/…, qui appellent les mêmes
// méthodes de modèle que la v1 : un changement de type AJOUTE une ligne datée
// au journal, il ne réécrit jamais l'histoire (registre légal de l'ASBL).

export type MembershipFeeStatus = Option & { requested_on: string | null; paid_on: string | null; reminder_on: string | null };

export type MemberRow = {
  id: number;
  member: string;
  other_addresses: number;
  email: string | null;
  type: Option;
  joined_on: string | null;
  effectif_since: string | null;
  fee: MembershipFeeStatus;
  fee_due: number | null;
  account: boolean;
  address: string | null;
  address_multiligne: boolean;
  left_on: string | null;
  field_values: { joined_on: string | null; address: string };
};

export type MemberList = Pick<AdministrationHome, "context" | "bar"> & {
  columns: Columns;
  filters: { membership_type: string | null; fee_status: string | null };
  counts: { types: Record<string, number>; membership_fees: Record<string, number> };
  rows: MemberRow[];
  total: number;
  totals: { fee_due: number };
  none: boolean;
  options: { types: Option[]; membership_fees: Option[]; exits: Option[] };
  // A17 : l'admin du hub décide les demandes et lance les envois groupés.
  admin: boolean;
  requests: HeadcountRequest[];
  next_ag: string | null;
  // null : pas admin du hub (seul un admin envoie).
  sendings: GroupSendings | null;
  links: { new_item: string; promote: string; fee_scale: string };
};

export type HeadcountRequest = { id: number; name: string; requested_on: string; motivation: string | null };

export type GroupSendings = {
  // nombre : les demandes qui partiraient aujourd'hui (mêmes règles que l'envoi).
  // null une fois l'année de la campagne finie : on ne demande pas 2026 en 2027.
  campagne: { until_date: string; number: number } | null;
  value: number;
  invitation: number;
  invitation_pending: number;
};

export type MemberRecord = {
  id: number;
  name: string;
  email: string | null;
  type: Option;
  membership_fee: Option;
  joined_on: string | null;
  effectif_since: string | null;
  account: boolean;
  account_in_silence: boolean;
  structure: string | null;
  register: { address: string; left_on: string | null; leave_reason: string | null; reason: string | null };
  journal_types: { type: string; effective_on: string }[];
  membership_fees: { id: number; from: string; until: string; amount_cents: number; status: string; paid_on: string | null }[];
  to_settle: {
    id: number;
    amount_cents: number;
    from: string;
    until: string;
    requested_on: string | null;
    reminder_on: string | null;
    possible_reminder: boolean;
  } | null;
  addresses: {
    // null : un admin du hub les gère ici. Sinon pourquoi pas : la personne a un
    // compte (elle les gère dans « Mon compte »), ou on n'est pas admin du hub.
    refusal: { code: "compte_gere_par_la_personne" | "admins_seulement"; message: string } | null;
    main: string | null;
    secondary: { id: number; email: string; confirmed: boolean }[];
  };
};

export const MEMBER_FILTERS = ["structure_id", "fiscal_year", "membership_type", "fee_status"] as const;

export function memberQuery(params: URLSearchParams): string {
  const p = new URLSearchParams();
  for (const key of MEMBER_FILTERS) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return `/my/administration/members${q ? `?${q}` : ""}`;
}

export function useMembers(params: URLSearchParams, active: boolean) {
  const path = memberQuery(params);
  return useQuery<MemberList>({
    queryKey: ["administratif", "membres", path],
    queryFn: ({ signal }) => api<{ administration_members: MemberList }>(path, { signal }).then((r) => r.administration_members),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export function useMember(id: number | null) {
  return useQuery<MemberRecord>({
    queryKey: ["administratif", "membre", id],
    queryFn: ({ signal }) => api<{ member: MemberRecord }>(`/my/administration/members/${id}`, { signal }).then((r) => r.member),
    enabled: id !== null,
  });
}

// UNE cellule du tableau (date d'adhésion ou domicile), comme la v1.
export function saveMemberField(id: number, field: string, value: string | string[]) {
  return api<{ row: MemberRow }>(`/my/administration/members/${id}/field`, { method: "PATCH", body: { field: field, value: value } }).then((r) => r.row);
}

const action = (id: number, name: string) => `/administratio/members/${id}/${name}`;

// Le type change à une date : une ligne de plus au journal des types.
export const changeType = (id: number, type: string, date: string) =>
  api<unknown>(action(id, "change_type"), { method: "PATCH", body: { membership_type: type, effective_on: date } });
export const markPaid = (id: number, date: string) => api<unknown>(action(id, "mark_fee_paid"), { method: "PATCH", body: { paid_on: date } });
export const sendReminder = (id: number) => api<unknown>(action(id, "send_fee_reminder"), { method: "POST" });
export const saveRegistre = (id: number, register: { address: string; left_on: string; leave_reason: string }) =>
  api<unknown>(action(id, "update_registry"), { method: "PATCH", body: register });
// Ajouter un membre à la main (v1 `members#new` et `create`) : nom + e-mail ; le
// membre global est créé ou retrouvé, puis son adhésion dans le hub. Rend l'adhésion.
export const addMember = (body: { name: string; email: string; membership_type: string; joined_on: string }) =>
  api<{ member_enrollment: { id: number } }>("/administratio/members", { method: "POST", body: body }).then((r) => r.member_enrollment);
export const createAccount = (id: number) => api<{ email_sent: boolean }>(action(id, "create_user_account"), { method: "POST" });

const addresses = (id: number, continuation = "") => `/my/administration/members/${id}/addresses${continuation}`;

export const addAddress = (id: number, email: string) => api<{ member: MemberRecord }>(addresses(id), { method: "POST", body: { email } }).then((r) => r.member);
export const removeAddress = (id: number, emailId: number) => api<{ member: MemberRecord }>(addresses(id, `/${emailId}`), { method: "DELETE" }).then((r) => r.member);
export const resendLink = (id: number, emailId: number) =>
  api<{ member: MemberRecord }>(addresses(id, `/${emailId}/resend`), { method: "POST" }).then((r) => r.member);
export const renderMain = (id: number, emailId: number) =>
  api<{ member: MemberRecord }>(addresses(id, `/${emailId}/primary`), { method: "PATCH" }).then((r) => r.member);

// ── A17 : les gestes de masse (réservés aux admins du hub) ───────────────────

// Une demande « devenir effectif » se décide : acceptée à une date (par défaut
// celle de la prochaine AG), ou déclinée (la personne reste adhérente).
export const acceptRequest = (id: number, date: string) =>
  api<unknown>(`/administratio/full-member-requests/${id}/accept`, { method: "PATCH", body: { effective_on: date } });
export const declineRequest = (id: number) => api<unknown>(`/administratio/full-member-requests/${id}/decline`, { method: "PATCH" });

// Les trois envois groupés : idempotents, chacun dit combien sont partis.
export type Sending = "fee_campaign" | "conversion_value_emails" | "conversion_invitations";
export const sendGroup = (sending: Sending) => api<{ sent: number }>(`/administratio/members/${sending}`, { method: "POST" }).then((r) => r.sent);

export type Promotion = Pick<AdministrationHome, "context" | "bar"> & {
  admin: boolean;
  // null : pas admin du hub (les adresses des contacts ne sortent pas).
  contacts: { id: number; name: string; email: string }[] | null;
  // La fin de l'adhésion offerte qu'ouvre une promotion.
  offered_until: string;
};

export function usePromotion(active: boolean) {
  return useQuery<Promotion>({
    queryKey: ["administratif", "promotion"],
    queryFn: ({ signal }) => api<{ administration_promotion: Promotion }>("/my/administration/members/contacts", { signal }).then((r) => r.administration_promotion),
    enabled: active,
  });
}

export const promoteContacts = (ids: number[], welcome: boolean) =>
  api<{ promoted: number }>("/administratio/members/promote_contacts", { method: "POST", body: { contact_ids: ids, send_welcome: welcome } }).then((r) => r.promoted);

export type RateScaleRow = {
  id: number;
  type: Option;
  structure: string | null;
  amount_cents: number;
  from: string;
  until: string | null;
  started: boolean;
};

export type RateScale = Pick<AdministrationHome, "context" | "bar"> & {
  admin: boolean;
  rows: RateScaleRow[];
  options: { types: Option[]; structures: Option[]; default_structure: string | null };
  news_item: { type: string; from: string };
};

export function useRateScale(active: boolean) {
  return useQuery<RateScale>({
    queryKey: ["administratif", "bareme"],
    queryFn: ({ signal }) => api<{ administration_rate_scale: RateScale }>("/my/administration/members/fee-scale", { signal }).then((r) => r.administration_rate_scale),
    enabled: active,
  });
}

export type NewPeriod = { membership_type: string; amount_euros: string; valid_from: string; valid_until: string; structure_id: string };
export const addPeriod = (p: NewPeriod) =>
  api<{ rate: { id: number } }>("/administratio/membership_fee_rates", {
    method: "POST",
    body: { ...p, valid_until: p.valid_until || undefined, structure_id: p.structure_id || undefined },
  }).then((r) => r.rate);
export const deletePeriod = (id: number) => api<unknown>(`/administratio/membership_fee_rates/${id}`, { method: "DELETE" });
