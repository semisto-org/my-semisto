import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { myBarQueryKey } from "./myBar";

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
  // « Déplacer » (TaskMove) : seule une to-do de liste se déplace d'ici ;
  // `place` est la destination où elle est déjà.
  deplacable?: boolean;
  place?: string | null;
  // Les pastilles de la v1 : les personnes assignées (le prénom en `short`).
  assignees?: PersonneDeLigne[];
  // Une carte : pas de case, sa colonne dit où elle est (« Table de cartes : <colonne> »).
  carte?: boolean;
  colonne?: string | null;
  // Le pôle du projet (la pastille colorée) et le contenant de la ligne (sa liste, ou le tableau d'une carte).
  pole?: PoleDeLigne | null;
  lieu?: { id: number; title: string | null; url: string | null } | null;
  // Sa page React quand elle en a une (chemin de l'app).
  lien?: string | null;
};

export type PersonneDeLigne = { id: number; name: string; short: string };
export type PoleDeLigne = { key: string; label: string | null; color: string; ink: string };

export type Rappel = {
  id: number;
  title: string;
  due_on: string | null;
  hub_id: number;
  completed_at: string | null;
  // Né d'un message gardé de côté : « Voir le message » y ramène.
  saved_message_id?: number | null;
  // Le début de ses détails en texte brut (le post-it le montre), null sans détails.
  notes_excerpt?: string | null;
};

// Un rappel ouvert dans son panneau (GET /my/reminders/:id) : ses détails rendus
// et leur source pour l'éditeur, fichiers compris.
export type RappelDetaille = {
  id: number;
  title: string;
  due_on: string | null;
  completed: boolean;
  completed_at: string | null;
  notes_html: string | null;
  notes_source_html: string;
  saved_message_id: number | null;
};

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

function useGeste<V, R = unknown>(appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: appel,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: base });
      void client.invalidateQueries({ queryKey: homeQueryKey });
      void client.invalidateQueries({ queryKey: myBarQueryKey });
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

export function useRappel(id: number, hubId: number) {
  return useQuery({
    queryKey: [...base, "rappel", id],
    queryFn: ({ signal }) =>
      api<{ personal_reminder: RappelDetaille }>(`/my/reminders/${id}`, { signal, hubId }).then((r) => r.personal_reminder),
  });
}

export type ModificationRappel = { title?: string; due_on?: string | null; notes?: string };

export function useModifierRappel() {
  return useGeste((r: { id: number; hubId: number } & ModificationRappel) => {
    const { id, hubId, ...personal_reminder } = r;
    return api<{ personal_reminder: RappelDetaille }>(`/my/reminders/${id}`, { method: "PATCH", body: { personal_reminder }, hubId }).then(
      (x) => x.personal_reminder,
    );
  });
}

export function useSupprimerRappel() {
  return useGeste((r: { id: number; hubId: number }) => api(`/my/reminders/${r.id}`, { method: "DELETE", hubId: r.hubId }));
}

// Ce que la création rapide et « Déplacer » proposent, hub par hub
// (GET /my/tasks/choices) : les gestes se jouent dans le hub choisi.
export type ChoixReunion = { id: number; title: string; date: string; organizes: boolean };
export type ChoixDestination = { project: string; entries: { value: string; label: string }[] };
export type ChoixHub = HubRef & { projects: HubRef[]; meetings: ChoixReunion[]; destinations: ChoixDestination[] };

export function useChoix(enabled: boolean) {
  return useQuery({
    queryKey: [...base, "choix"],
    queryFn: ({ signal }) => api<{ my_task_choices: { hubs: ChoixHub[] } }>("/my/tasks/choices", { signal }).then((r) => r.my_task_choices.hubs),
    enabled,
  });
}

export type Destination = "project" | "meeting" | "reminder";
export type NouvelleTache = {
  hubId: number;
  title: string;
  destination: Destination;
  due_on?: string | null;
  project_id?: number | null;
  schedule_entry_id?: number | null;
};
export type CompteRendu = { destination: Destination; message: string; id?: number; url?: string };

export function useCreerTache() {
  return useGeste(({ hubId, ...corps }: NouvelleTache) =>
    api<{ my_task: CompteRendu }>("/my/tasks", { method: "POST", body: corps, hubId }).then((r) => r.my_task),
  );
}

export function useDeplacer() {
  return useGeste((t: { id: number; hubId: number | null; destination: string }) =>
    api<{ my_task: { id: number; place: string; message: string } }>(`/my/tasks/${t.id}/move`, {
      method: "PATCH",
      body: { destination: t.destination },
      hubId: t.hubId,
    }).then((r) => r.my_task),
  );
}

// Ranger un rappel : il naît en to-do dans la destination, le rappel s'efface.
export function useRangerRappel() {
  return useGeste((r: { id: number; hubId: number; destination: string }) =>
    api(`/my/reminders/${r.id}/move`, { method: "POST", body: { destination: r.destination }, hubId: r.hubId }),
  );
}

export function useArchiver() {
  return useGeste((t: { id: number; hubId: number | null }) => api(`/recordings/${t.id}/archive`, { method: "POST", hubId: t.hubId }));
}
