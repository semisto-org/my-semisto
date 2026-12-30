import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { api } from "./client";
import { homeQueryKey } from "./home";
import { myBarQueryKey } from "./myBar";

// « Mes tâches », tous hubs fusionnés (app/models/mes_taches.rb). Les gestes
// passent par la spine, avec le hub de la ligne en X-Hub-Id.

export type Task = {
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
  assignees?: RowPerson[];
  // Une carte : pas de case, sa colonne dit où elle est (« Table de cartes : <colonne> »).
  carte?: boolean;
  colonne?: string | null;
  // Le pôle du projet (la pastille colorée) et le contenant de la ligne (sa liste, ou le tableau d'une carte).
  pole?: RowPole | null;
  lieu?: { id: number; title: string | null; url: string | null } | null;
  // Sa page React quand elle en a une (chemin de l'app).
  lien?: string | null;
};

export type RowPerson = { id: number; name: string; short: string };
export type RowPole = { key: string; label: string | null; color: string; ink: string };

export type Reminder = {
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
export type DetailedReminder = {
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

export type Open = { date: string; hubs: HubRef[]; taches: Task[]; rappels: Reminder[] };
export type Finished = { hubs: HubRef[]; taches: Task[]; rappels: Reminder[] };
export type EntrustedGroup = { person: { id: number; name: string }; taches: Task[] };
export type Entrusted = { date: string; hubs: HubRef[]; groupes: EntrustedGroup[]; terminees: EntrustedGroup[] };

const base = ["my-tasks"] as const;

export function useOpen() {
  return useQuery({
    queryKey: [...base, "ouvertes"],
    queryFn: ({ signal }) => api<{ my_tasks: Open }>("/my/tasks", { signal }).then((r) => r.my_tasks),
  });
}

export function useFinished(enabled: boolean) {
  return useQuery({
    queryKey: [...base, "terminees"],
    queryFn: ({ signal }) => api<{ my_tasks: Finished }>("/my/tasks/completed", { signal }).then((r) => r.my_tasks),
    enabled,
  });
}

export function useEntrusted(enabled: boolean) {
  return useQuery({
    queryKey: [...base, "confiees"],
    queryFn: ({ signal }) => api<{ my_tasks: Entrusted }>("/my/tasks/delegated", { signal }).then((r) => r.my_tasks),
    enabled,
  });
}

function useAction<V, R = unknown>(call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation({
    mutationFn: call,
    onSettled: () => {
      void client.invalidateQueries({ queryKey: base });
      void client.invalidateQueries({ queryKey: homeQueryKey });
      void client.invalidateQueries({ queryKey: myBarQueryKey });
    },
  });
}

export function useCheck() {
  return useAction((t: { id: number; hubId: number | null; fait: boolean }) =>
    api(`/recordings/${t.id}`, { method: "PATCH", body: { completed: t.fait }, hubId: t.hubId }),
  );
}

export function useMyDay() {
  return useAction((t: { id: number; hubId: number | null; dedans: boolean }) =>
    api(`/recordings/${t.id}/up_next`, { method: t.dedans ? "POST" : "DELETE", hubId: t.hubId }),
  );
}

export function useCheckReminder() {
  return useAction((r: { id: number; hubId: number; fait: boolean }) =>
    api(`/my/reminders/${r.id}`, { method: "PATCH", body: { personal_reminder: { completed: r.fait } }, hubId: r.hubId }),
  );
}

export function useReminder(id: number, hubId: number) {
  return useQuery({
    queryKey: [...base, "rappel", id],
    queryFn: ({ signal }) =>
      api<{ personal_reminder: DetailedReminder }>(`/my/reminders/${id}`, { signal, hubId }).then((r) => r.personal_reminder),
  });
}

export type ReminderChange = { title?: string; due_on?: string | null; notes?: string };

export function useEditReminder() {
  return useAction((r: { id: number; hubId: number } & ReminderChange) => {
    const { id, hubId, ...personal_reminder } = r;
    return api<{ personal_reminder: DetailedReminder }>(`/my/reminders/${id}`, { method: "PATCH", body: { personal_reminder }, hubId }).then(
      (x) => x.personal_reminder,
    );
  });
}

export function useDeleteReminder() {
  return useAction((r: { id: number; hubId: number }) => api(`/my/reminders/${r.id}`, { method: "DELETE", hubId: r.hubId }));
}

// Ce que la création rapide et « Déplacer » proposent, hub par hub
// (GET /my/tasks/choices) : les gestes se jouent dans le hub choisi.
export type MeetingChoice = { id: number; title: string; date: string; organizes: boolean };
export type DestinationChoice = { project: string; entries: { value: string; label: string }[] };
export type HubChoice = HubRef & { projects: HubRef[]; meetings: MeetingChoice[]; destinations: DestinationChoice[] };

export function useChoice(enabled: boolean) {
  return useQuery({
    queryKey: [...base, "choix"],
    queryFn: ({ signal }) => api<{ my_task_choices: { hubs: HubChoice[] } }>("/my/tasks/choices", { signal }).then((r) => r.my_task_choices.hubs),
    enabled,
  });
}

export type Destination = "project" | "meeting" | "reminder";
export type NewTask = {
  hubId: number;
  title: string;
  destination: Destination;
  due_on?: string | null;
  project_id?: number | null;
  schedule_entry_id?: number | null;
};
export type Minutes = { destination: Destination; message: string; id?: number; url?: string };

export function useCreateTask() {
  return useAction(({ hubId, ...body }: NewTask) =>
    api<{ my_task: Minutes }>("/my/tasks", { method: "POST", body: body, hubId }).then((r) => r.my_task),
  );
}

export function useMove() {
  return useAction((t: { id: number; hubId: number | null; destination: string }) =>
    api<{ my_task: { id: number; place: string; message: string } }>(`/my/tasks/${t.id}/move`, {
      method: "PATCH",
      body: { destination: t.destination },
      hubId: t.hubId,
    }).then((r) => r.my_task),
  );
}

// Ranger un rappel : il naît en to-do dans la destination, le rappel s'efface.
export function useFileReminder() {
  return useAction((r: { id: number; hubId: number; destination: string }) =>
    api(`/my/reminders/${r.id}/move`, { method: "POST", body: { destination: r.destination }, hubId: r.hubId }),
  );
}

export function useArchive() {
  return useAction((t: { id: number; hubId: number | null }) => api(`/recordings/${t.id}/archive`, { method: "POST", hubId: t.hubId }));
}
