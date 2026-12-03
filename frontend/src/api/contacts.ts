import { keepPreviousData, useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";

// La liste de la lentille Contacts (GET /my/contacts), réservée à la lentille
// `contacto` (403 `insufficient_scope` sans elle). Les types suivent l'entrée
// OpenAPI de la même route. Une ligne ne porte que ce que l'écran v1 montre ;
// la cellule « Accès » n'est remplie que pour les admins du hub.

export type AccesContact = "membre" | "promouvoir" | "sans_email";

export type LigneContact = {
  id: number;
  nom: string;
  initiales: string;
  organisation: boolean;
  ligne: string | null;
  url: string;
  organisations: string[];
  etiquettes: string[];
  acces: AccesContact | null;
  derniere_visite: string | null;
  jamais_venu: boolean;
  mis_a_jour: string;
};

export type ListeContacts = {
  type: "person" | "organisation";
  filtres: { q: string; tag_id: number | null; acces: "on" | "off" | null; tri: "nom" | "maj"; sens: "asc" | "desc" };
  etiquettes: { id: number; nom: string }[];
  total: number;
  page: number;
  pages: number;
  par_page: number;
  autre_famille: number | null;
  admin: boolean;
  liens: { nouveau: string; doublons: string; fusion: string };
  lignes: LigneContact[];
};

export function useContacts(params: URLSearchParams, enabled = true) {
  const requete = params.toString();
  return useQuery<ListeContacts>({
    queryKey: ["contacts", "liste", requete],
    queryFn: ({ signal }) => api<{ contacts_liste: ListeContacts }>(`/my/contacts${requete ? `?${requete}` : ""}`, { signal }).then((r) => r.contacts_liste),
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
export function usePromouvoirContact() {
  const client = useQueryClient();
  return useMutation({
    mutationFn: (id: number) => api<{ id: number; already_member: boolean }>(`/contacto/contacts/${id}/portal_access`, { method: "POST" }),
    onSuccess: () => client.invalidateQueries({ queryKey: ["contacts", "liste"] }),
  });
}
