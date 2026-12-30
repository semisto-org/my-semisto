import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { AccueilAdministratif, Option } from "./administratif";

// Les Assemblées générales et la Gouvernance d'Administratif
// (GET /my/administration/assemblies et /gouvernance), réservées à la lentille
// `administratio`. Les gestes passent par l'API existante, qui appelle les
// mêmes méthodes de modèle que la v1 : /administratio/general_assemblies et
// /administratio/mandates (admins du hub). Les registres légaux de l'ASBL
// gardent leur histoire : un mandat qui prend fin reste au conseil, daté.

export type DocumentAg = { id: number; nom: string; url: string };

export type Assemblee = {
  id: number;
  held_on: string;
  title: string | null;
  notes: string | null;
  structure: { id: number; nom: string } | null;
  documents: DocumentAg[];
  // Pourquoi elle ne se supprime pas (elle a approuvé des comptes), sinon null.
  suppression: string | null;
};

export type ListeAssemblees = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  prochaine: (Assemblee & { jours: number }) | null;
  lignes: Assemblee[];
  aucune: boolean;
  structures: { id: number; nom: string }[];
  structure_defaut: number | null;
};

const filtres = (params: URLSearchParams) => {
  const p = new URLSearchParams();
  for (const cle of ["structure_id", "fiscal_year"]) {
    const v = params.get(cle);
    if (v) p.set(cle, v);
  }
  const q = p.toString();
  return q ? `?${q}` : "";
};

export function useAssemblees(params: URLSearchParams, actif: boolean) {
  const chemin = `/my/administration/assemblies${filtres(params)}`;
  return useQuery<ListeAssemblees>({
    queryKey: ["administratif", "assemblees", chemin],
    queryFn: ({ signal }) => api<{ administratif_assemblees: ListeAssemblees }>(chemin, { signal }).then((r) => r.administratif_assemblees),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export type SaisieAssemblee = { held_on: string; title: string; notes: string; structure_id: string; documents: string[] };

export const enregistrerAssemblee = (id: number | null, corps: SaisieAssemblee) =>
  api<{ assembly: { id: number } }>(id ? `/administratio/general_assemblies/${id}` : "/administratio/general_assemblies", {
    method: id ? "PATCH" : "POST",
    body: corps,
  }).then((r) => r.assembly);
export const supprimerAssemblee = (id: number) => api<void>(`/administratio/general_assemblies/${id}`, { method: "DELETE" });
export const retirerDocument = (id: number, documentId: number) =>
  api<unknown>(`/administratio/general_assemblies/${id}/documents/${documentId}`, { method: "DELETE" });

// ── La gouvernance ───────────────────────────────────────────────────────────

export type Mandat = {
  id: number;
  full_name: string;
  role: Option;
  member_id: number | null;
  starts_on: string;
  ends_on: string | null;
  ended_on: string | null;
  published_on: string | null;
  appointed_by_assembly_id: number | null;
  nomme_par: string | null;
  notes: string | null;
  alertes: Option[];
};

// Un hub sans structure : `structure`, `ubo` et `registre` à null, listes vides.
export type Gouvernance = Pick<AccueilAdministratif, "contexte" | "barre"> & {
  structure: { id: number; nom: string } | null;
  admin: boolean;
  conseil: { en_fonction: Mandat[]; termines: Mandat[] };
  comptes: { id: number; titre: string; etape: string; texte: string; en_retard: boolean; url: string }[];
  ubo: { statut: "never" | "changed" | "overdue" | "ok"; texte: string; confirme_le: string | null; echeance: string | null } | null;
  registre: { effectifs: number; pdf: string; sans_domicile: { id: number; nom: string; url: string }[] } | null;
  options: { roles: Option[]; structures: Option[]; membres: Option[]; assemblees: Option[] } | null;
};

export function useGouvernance(params: URLSearchParams, actif: boolean) {
  const chemin = `/my/administration/governance${filtres(params)}`;
  return useQuery<Gouvernance>({
    queryKey: ["administratif", "gouvernance", chemin],
    queryFn: ({ signal }) => api<{ administratif_gouvernance: Gouvernance }>(chemin, { signal }).then((r) => r.administratif_gouvernance),
    enabled: actif,
    placeholderData: keepPreviousData,
  });
}

export const confirmerUbo = (structureId: number, date: string) =>
  api<{ administratif_gouvernance: Gouvernance }>("/my/administration/governance/ubo", {
    method: "POST",
    body: { structure_id: structureId, confirmed_on: date },
  }).then((r) => r.administratif_gouvernance);

export type SaisieMandat = {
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

export const enregistrerMandat = (id: number | null, corps: SaisieMandat) =>
  api<{ board_mandate: { id: number } }>(id ? `/administratio/mandates/${id}` : "/administratio/mandates", { method: id ? "PATCH" : "POST", body: corps }).then(
    (r) => r.board_mandate,
  );
export const supprimerMandat = (id: number) => api<void>(`/administratio/mandates/${id}`, { method: "DELETE" });
