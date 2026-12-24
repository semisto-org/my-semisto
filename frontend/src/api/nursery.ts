import { useMutation, useQuery } from "@tanstack/react-query";
import { api } from "./client";

// GET /api/v1/my/nursery and POST /my/nursery/requests
// (app/controllers/api/v1/my_nursery_controller.rb): the nursery's latest plant
// list, how to reach it, and a request sent by e-mail. Members whose membership
// is paid only (403 not_in_good_standing).

export type PlantStatus = "available" | "growing";

// Blank keys are left out by the server.
export type NurseryPlant = {
  name: string;
  variety?: string;
  latin?: string;
  quantity?: number;
  status: PlantStatus;
  note?: string;
};

export type NurserySection = { name: string; price_note?: string; plants: NurseryPlant[] };

export type Nursery = {
  list: { id: number; name: string; published_on: string; sections: NurserySection[] } | null;
  contact: { email: string; member: { id: number; name: string; city: string | null; avatar_url: string | null } | null } | null;
  reply_to: string;
};

export function useNursery() {
  return useQuery<Nursery>({
    queryKey: ["my-nursery"],
    queryFn: ({ signal }) => api<{ nursery: Nursery }>("/my/nursery", { signal }).then((r) => r.nursery),
  });
}

export function useNurseryRequest() {
  return useMutation({
    mutationFn: (body: { message: string; plants: string[] }) => api<{ notice: string }>("/my/nursery/requests", { method: "POST", body }),
  });
}
