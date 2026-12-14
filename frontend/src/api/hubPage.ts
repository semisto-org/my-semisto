import { useQuery } from "@tanstack/react-query";
import { api } from "./client";

// The hub page (#376), app/controllers/api/v1/my_hub_pages_controller.rb and app/models/hub_page.rb: the latest
// monthly news, the next events, the newcomers and the admins of ONE of my hubs. A hub I am not a member of is a 404.
// An empty block is null: the page does not draw it.

export type HubPageNews = { id: number; title: string; published_on: string; month: string; lead: string | null };

export type HubPageEvent = {
  id: number;
  title: string;
  starts_at: string;
  all_day: boolean;
  pole: { key: string; label: string } | null;
  openable: boolean;
  website_url: string | null;
};

export type HubPageNewcomer = { id: number; name: string; role: string; commune: string | null };

export type HubPageAdmin = { id: number; name: string; me: boolean };

export type HubPage = {
  id: number;
  name: string;
  news: HubPageNews | null;
  upcoming: HubPageEvent[] | null;
  newcomers: HubPageNewcomer[] | null;
  admins: HubPageAdmin[] | null;
};

export function useHubPage(id: number) {
  return useQuery<HubPage>({
    queryKey: ["hub-page", id],
    queryFn: ({ signal }) => api<{ hub_page: HubPage }>(`/my/hubs/${id}/page`, { signal }).then((r) => r.hub_page),
    enabled: Number.isInteger(id) && id > 0,
  });
}
