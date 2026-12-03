import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";

// « Mes tâches », tous hubs fusionnés (app/models/mes_taches.rb). Les gestes
// passent par la spine, avec le hub de la ligne en X-Hub-Id.

export type Tache = {
  id: number;
  title: string;
  type: string;
  due_on: string | null;
  project: string | null;
  project_id: number | null;
  hub_id: number | null;
  list: string | null;
  prioritaire: boolean;
  completable: boolean;
  // Under a project's To-dos tool: opens on the React page.
  in_todoset?: boolean;
  completed_at?: string | null;
};

export type Rappel = { id: number; title: string; due_on: string | null; hub_id: number; completed_at: string | null };

export type HubRef = { id: number; name: string };

export type Ouvertes = { date: string; hubs: HubRef[]; taches: Tache[]; rappels: Rappel[] };
export type Terminees = { hubs: HubRef[]; taches: Tache[]; rappels: Rappel[] };
export type GroupeConfie = { person: { id: number; name: string }; taches: Tache[] };
export type Confiees = { date: string; hubs: HubRef[]; groupes: GroupeConfie[]; terminees: GroupeConfie[] };

const base = ["my-tasks"] as const;

export function useOuvertes() {
  return useQuery({
    queryKey: [...base, "ouvertes"],
    queryFn: ({ signal }) => api<{ my_tasks: Ouvertes }>("/my/tasks", { signal }).then((r) => r.my_tasks),
  });
}

export function useTerminees(enabled: boolean) {
  return useQuery({
    queryKey: [...base, "terminees"],
    queryFn: ({ signal }) => api<{ my_tasks: Terminees }>("/my/tasks/completed", { signal }).then((r) => r.my_tasks),
    enabled,
  });
}

export function useConfiees(enabled: boolean) {
  return useQuery({
    queryKey: [...base, "confiees"],
    queryFn: ({ signal }) => api<{ my_tasks: Confiees }>("/my/tasks/delegated", { signal }).then((r) => r.my_tasks),
    enabled,
  });
}

function useGeste<V>(appel: (v: V) => Promise<unknown>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: base });
      void client.invalidateQueries({ queryKey: homeQueryKey });
    },
  });
}

export function useCocher() {
  return useGeste((t: { id: number; hubId: number | null; fait: boolean }) =>
    api(`/recordings/${t.id}`, { method: "PATCH", body: { completed: t.fait }, hubId: t.hubId }),
  );
}

export function useMaJournee() {
  return useGeste((t: { id: number; hubId: number | null; dedans: boolean }) =>
    api(`/recordings/${t.id}/up_next`, { method: t.dedans ? "POST" : "DELETE", hubId: t.hubId }),
  );
}

export function useCocherRappel() {
  return useGeste((r: { id: number; hubId: number; fait: boolean }) =>
    api(`/my/reminders/${r.id}`, { method: "PATCH", body: { personal_reminder: { completed: r.fait } }, hubId: r.hubId }),
  );
}
