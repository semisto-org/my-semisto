import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AdministrationHome, Option } from "./administration";

// Les Assemblées générales et la Gouvernance d'Administratif
// (GET /my/administration/assemblies et /gouvernance), réservées à la lentille
// `administratio`. Les gestes passent par l'API existante, qui appelle les
// mêmes méthodes de modèle que la v1 : /administratio/general_assemblies et
// /administratio/mandates (admins du hub). Les registres légaux de l'ASBL
// gardent leur histoire : un mandat qui prend fin reste au conseil, daté.

export type DocumentAg = { id: number; nom: string; url: string };

export type Assembly = {
  id: number;
  held_on: string;
  title: string | null;
  notes: string | null;
  structure: { id: number; nom: string } | null;
  documents: DocumentAg[];
  // Pourquoi elle ne se supprime pas (elle a approuvé des comptes), sinon null.
  suppression: string | null;
};

export type AssemblyList = Pick<AdministrationHome, "contexte" | "barre"> & {
  prochaine: (Assembly & { jours: number }) | null;
  lignes: Assembly[];
  aucune: boolean;
  structures: { id: number; nom: string }[];
  default_structure: number | null;
};

const filters = (params: URLSearchParams) => {
  const p = new URLSearchParams();
  for (const key of ["structure_id", "fiscal_year"]) {
    const v = params.get(key);
    if (v) p.set(key, v);
  }
  const q = p.toString();
  return q ? `?${q}` : "";
};

export function useAssemblies(params: URLSearchParams, active: boolean) {
  const path = `/my/administration/assemblies${filters(params)}`;
  return useQuery<AssemblyList>({
    queryKey: ["administratif", "assemblees", path],
    queryFn: ({ signal }) => api<{ administration_assemblies: AssemblyList }>(path, { signal }).then((r) => r.administration_assemblies),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export type AssemblyInput = { held_on: string; title: string; notes: string; structure_id: string; documents: string[] };

export const saveAssembly = (id: number | null, body: AssemblyInput) =>
  api<{ assembly: { id: number } }>(id ? `/administratio/general_assemblies/${id}` : "/administratio/general_assemblies", {
    method: id ? "PATCH" : "POST",
    body: body,
  }).then((r) => r.assembly);
export const deleteAssembly = (id: number) => api<void>(`/administratio/general_assemblies/${id}`, { method: "DELETE" });
export const removeDocument = (id: number, documentId: number) =>
  api<unknown>(`/administratio/general_assemblies/${id}/documents/${documentId}`, { method: "DELETE" });

// ── La gouvernance ───────────────────────────────────────────────────────────

export type Mandate = {
  id: number;
  full_name: string;
  role: Option;
  member_id: number | null;
  starts_on: string;
  ends_on: string | null;
  ended_on: string | null;
  published_on: string | null;
  appointed_by_assembly_id: number | null;
  named_by: string | null;
  notes: string | null;
  alerts: Option[];
};

// Un hub sans structure : `structure`, `ubo` et `registre` à null, listes vides.
export type Governance = Pick<AdministrationHome, "contexte" | "barre"> & {
  structure: { id: number; nom: string } | null;
  admin: boolean;
  conseil: { in_office: Mandate[]; finished: Mandate[] };
  comptes: { id: number; titre: string; etape: string; texte: string; en_retard: boolean; url: string }[];
  ubo: { statut: "never" | "changed" | "overdue" | "ok"; texte: string; confirmed_on: string | null; echeance: string | null } | null;
  registre: { full_members: number; pdf: string; without_home: { id: number; nom: string; url: string }[] } | null;
  options: { roles: Option[]; structures: Option[]; membres: Option[]; assemblees: Option[] } | null;
};

export function useGovernance(params: URLSearchParams, active: boolean) {
  const path = `/my/administration/governance${filters(params)}`;
  return useQuery<Governance>({
    queryKey: ["administratif", "gouvernance", path],
    queryFn: ({ signal }) => api<{ administration_governance: Governance }>(path, { signal }).then((r) => r.administration_governance),
    enabled: active,
    placeholderData: keepPreviousData,
  });
}

export const confirmUbo = (structureId: number, date: string) =>
  api<{ administration_governance: Governance }>("/my/administration/governance/ubo", {
    method: "POST",
    body: { structure_id: structureId, confirmed_on: date },
  }).then((r) => r.administration_governance);

export type MandateInput = {
  structure_id: string;
  member_id: string;
  full_name: string;
  role: string;
  starts_on: string;
  ends_on: string;
  appointed_by_assembly_id: string;
  published_on: string;
  ended_on: string;
  notes: string;
};

export const saveMandate = (id: number | null, body: MandateInput) =>
  api<{ board_mandate: { id: number } }>(id ? `/administratio/mandates/${id}` : "/administratio/mandates", { method: id ? "PATCH" : "POST", body: body }).then(
    (r) => r.board_mandate,
  );
export const deleteMandate = (id: number) => api<void>(`/administratio/mandates/${id}`, { method: "DELETE" });
