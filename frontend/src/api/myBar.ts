import { useQuery } from "@tanstack/react-query";
import { api } from "./client";
import type { Evenement, PoleLegende } from "./agenda";

// GET /api/v1/my/bar (app/models/my_bar.rb): what the bottom personal bar shows
// before a panel opens, and the days of its Agenda panel. The counts are those
// of « Mes tâches », the events those of « Mon agenda » (today and the next six
// days), the hours those of today in the current hub.

export type NextEvent = Pick<Evenement, "id" | "title" | "starts_at" | "ends_at" | "location" | "video_url" | "openable" | "hub_id"> & {
  state: "soon" | "ongoing";
};

export type MyBarSummary = {
  date: string;
  tasks: { today: number; overdue: number; week: number };
  next_event: NextEvent | null;
  events: Evenement[];
  poles: PoleLegende[];
  // Null when the reader may not log time here.
  hours_today: number | null;
};

// Every task gesture (api/myTasks.ts) and a new timesheet invalidate it.
export const myBarQueryKey = ["my-bar"] as const;

export function useMyBar(enabled: boolean) {
  return useQuery<MyBarSummary>({
    queryKey: myBarQueryKey,
    enabled,
    queryFn: ({ signal }) => api<{ my_bar: MyBarSummary }>("/my/bar", { signal }).then((r) => r.my_bar),
    // The pill's state follows the clock on its own; the list itself is read again every five minutes.
    refetchInterval: 5 * 60_000,
  });
}
