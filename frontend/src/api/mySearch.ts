import { keepPreviousData, useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/search, tous hubs fusionnés ou un seul (app/models/personal_search.rb).
// Même index et même règle d'accès que l'écran v1, hub par hub : les contenus, et les
// sections projets, conversations (chat et messages directs) et contacts de la page v1.

export type Tool = "messages" | "todos" | "cards" | "files" | "events" | "checkins" | "chats" | "comments";
export type Sort = "best_match" | "most_recent";
export type Period = "last_12_months" | "all_time";

export type Result = {
  id: number;
  hub_id: number;
  type: string;
  type_label: string;
  title: string;
  canceled: boolean;
  contenant: string | null;
  excerpt: { text: string; found: boolean }[] | null;
  project: { id: number; name: string };
  author: string | null;
  date: string;
  // Les extras par type de la v1 (ISC-176).
  event: { start: string | null; all_day: boolean } | null;
  task: { done: boolean; assigned: string[] } | null;
};

export type Segment = { text: string; found: boolean };

// Une ligne de chat ou un message direct (hors des contenus : leur propre section).
export type Conversation = {
  kind: "chat" | "ping";
  label: string;
  excerpt: Segment[];
  author: string | null;
  date: string;
  location: string;
  // Le chemin de la Messagerie, ancre du message comprise (`/app/messaging/...`).
  url: string;
  hub_id: number;
};

export type FoundProject = { id: number; name: string; hub_id: number };
export type FoundContact = { id: number; name: string; email: string | null; hub_id: number };

export type Search = {
  q: string;
  tool: Tool | null;
  sort_order: Sort;
  period: Period;
  // L'auteur retenu (id), ou null ; `ignored_person` : celui qu'on a demandé n'est pas dans ces hubs.
  person: number | null;
  ignored_person: boolean;
  without_chats: boolean;
  archives: boolean;
  // Le hub retenu quand on cherche dans un seul.
  hub_id: number | null;
  // Les projets retenus par le filtre (ceux que je peux lire).
  projects: { id: number; name: string }[];
  hubs: { id: number; name: string }[];
  tools: { key: Tool; label: string }[];
  results: Result[];
  // Plus de résultats que le plafond (100) : on invite à préciser.
  truncated: boolean;
  found_projects: FoundProject[];
  conversations: Conversation[];
  contacts: FoundContact[];
  facets: { people: { id: number; name: string }[]; projects: { id: number; name: string; hub_id: number }[] };
};

export type Criteria = {
  q: string;
  tool: Tool | null;
  sort_order: Sort;
  period: Period;
  // Un id d'auteur, ou "".
  person: string;
  sansChats: boolean;
  archives: boolean;
  // Des ids de projets.
  projects: string[];
  // Un id de hub, ou "" pour tous mes hubs.
  hub: string;
};

export function useSearch(c: Criteria) {
  return useQuery<Search>({
    queryKey: ["my-search", c.q, c.tool, c.sort_order, c.period, c.person, c.sansChats, c.archives, c.projects, c.hub],
    queryFn: ({ signal }) => {
      const p = new URLSearchParams({ q: c.q, sort: c.sort_order, period: c.period });
      if (c.tool) p.set("tool", c.tool);
      if (c.person) p.set("person", c.person);
      if (c.sansChats) p.set("without_chats", "1");
      if (c.archives) p.set("archived", "1");
      if (c.projects.length > 0) p.set("projects", c.projects.join(","));
      if (c.hub) p.set("hub_id", c.hub);
      return api<{ my_search: Search }>(`/my/search?${p}`, { signal }).then((r) => r.my_search);
    },
    enabled: c.q !== "",
    // Changer un filtre garde les listes de filtres (et le focus dans leur champ) pendant la relecture.
    placeholderData: keepPreviousData,
  });
}
