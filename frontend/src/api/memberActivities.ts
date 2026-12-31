import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, api } from "./client";
import type { SharedProgram } from "./academyProgram";
import { sendFile } from "./directUpload";

// GET /api/v1/my/activities (app/models/member_activities_screen.rb) : « Mes
// activités » de l'Espace Membre, ce que lit l'écran v1 /my/academy, pour MA
// fiche membre, tous mes hubs (aucun X-Hub-Id). Les libellés (statut, dates,
// compteurs) arrivent écrits par le serveur, dans les clés i18n de la v1.

export type ActivityCard = {
  id: number;
  name: string;
  type: string | null;
  status: { key: string; label: string; color: string };
  dates: string;
  sessions: string | null;
  documents: string | null;
  album: boolean;
  href: string;
};

export type ActivitySection = { key: "ongoing" | "upcoming" | "past"; label: string; color: string; activities: ActivityCard[] };

export type MyActivities = { trainer_space: string | null; whatsapp_url: string; sections: ActivitySection[] };

export function useMyActivities() {
  return useQuery<MyActivities>({
    queryKey: ["my-activities"],
    queryFn: ({ signal }) => api<{ member_activities: MyActivities }>("/my/activities", { signal }).then((r) => r.member_activities),
  });
}

// GET /api/v1/my/activities/:id (app/models/member_activity_screen.rb) : la
// fiche d'une activité, ce que lit l'écran v1 /my/academy/:id. Une activité
// qui ne m'est pas accessible répond 404.

export type ActivityDocument = { id: number; name: string; meta: string | null; date: string | null; download_url: string | null };

export type InfosPractices = {
  locations: { name: string; address: string | null }[];
  day_program_html?: string | null;
  meals_html: string | null;
  accommodation_html: string | null;
  packing: string[];
};

// Mon avis sur une session (ISC-270) : rien (pas inscrit·e, ou session pas
// encore commencée), le formulaire, ou l'avis donné, qui ne se modifie plus.
export type SessionReview = { state: "open" } | { state: "done"; rating: number; would_recommend: boolean | null; comment: string | null };

type SessionBody = {
  notes_html: string | null;
  practical: InfosPractices | null;
  album_url: string | null;
  // Le lien tel qu'enregistré, pour le formulaire du formateur ; null sans `trainer_tools`.
  album_input: string | null;
  documents: ActivityDocument[];
  feedback: SessionReview | null;
};

export type FeaturedSession = SessionBody & {
  id: number;
  state: "past" | "ongoing" | "upcoming" | "undated" | "cancelled";
  eyebrow: string;
  countdown: string | null;
  heading: string;
  dates: string | null;
  appointment: string | null;
};

export type TimelineSession = SessionBody & {
  id: number;
  index: number;
  topic: string;
  dates: string;
  state: FeaturedSession["state"];
  pill: { key: "cancelled" | "past" | "next" | "upcoming"; label: string };
};

export type CarpoolStatus = "none" | "seeking" | "offering";

export type Passenger = { id: number; first_name: string; place: string; contactable: boolean };

// Le covoiturage d'un·e inscrit·e (v1 `academy/_carpooling`) : mon trajet, et
// les listes anonymisées des autres (prénom et lieu de départ, jamais d'adresse).
export type Carpool = {
  can_act: boolean;
  mine: {
    place: string;
    status: { key: CarpoolStatus; label: string; color: string };
    city: string;
    postal_code: string;
    country: string;
  };
  options: { key: CarpoolStatus; label: string; color: string }[];
  countries: { code: string; label: string }[];
  drivers: { title: string; riders: Passenger[] };
  seekers: { title: string; riders: Passenger[] };
};

// Le formateur qui lit la fiche (formateur ET non inscrit) : dépôt, retrait, album.
export type TrainerTools = { max_bytes: number; sessions: { id: number; label: string }[] };

export type ActivityRecord = {
  id: number;
  trainer_space: string | null;
  name: string;
  eyebrow: string;
  album_url: string | null;
  progress: { label: string; percent: number } | null;
  registration: { state: string; label: string; amounts: string | null } | null;
  featured: FeaturedSession | null;
  sessions: TimelineSession[];
  // The day-by-day programme, once the team shares it.
  program?: SharedProgram | null;
  general_documents: ActivityDocument[];
  documents_empty: boolean;
  carpooling: Carpool | null;
  trainer_tools: TrainerTools | null;
  participants: { name: string; email: string | null; phone: string | null }[] | null;
  whatsapp_url: string;
  v1_href: string;
};

export function useActivityRecord(id: string | undefined) {
  return useQuery<ActivityRecord>({
    queryKey: ["my-activity", id],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ member_activity: ActivityRecord }>(`/my/activities/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.member_activity),
  });
}

// POST /api/v1/my/activities/:id/sessions/:session_id/feedback : la fiche relue
// revient avec la réponse ; un refus porte son code et sa phrase (`message`).
export type NewReview = { sessionId: number; rating: number; would_recommend: boolean; comment: string };

export function useGiveReview(activityId: number) {
  const client = useQueryClient();
  return useMutation<{ record_sheet: ActivityRecord; notice: string }, Error, NewReview>({
    mutationFn: ({ sessionId, ...body }) =>
      api<{ member_activity: ActivityRecord; notice: string }>(`/my/activities/${activityId}/sessions/${sessionId}/feedback`, {
        method: "POST",
        body: body,
      }).then((r) => ({ record_sheet: r.member_activity, notice: r.notice })),
    onSuccess: ({ record_sheet: record }) => client.setQueryData(["my-activity", String(activityId)], record),
    // Un avis déjà donné (409, depuis un autre onglet) : la fiche relue montre l'avis rendu.
    onError: (err) => {
      if (err instanceof ApiError && err.status === 409) void client.invalidateQueries({ queryKey: ["my-activity", String(activityId)] });
    },
  });
}

// PATCH /api/v1/my/activities/:id/carpooling : mon trajet ; la fiche relue revient.
export type MyTrip = { carpooling: CarpoolStatus; departure_city: string; departure_postal_code: string; departure_country: string };

export function useMyTrip(activityId: number) {
  const client = useQueryClient();
  return useMutation<{ record_sheet: ActivityRecord; notice: string }, Error, MyTrip>({
    mutationFn: (body) =>
      api<{ member_activity: ActivityRecord; notice: string }>(`/my/activities/${activityId}/carpooling`, { method: "PATCH", body: body }).then((r) => ({
        record_sheet: r.member_activity,
        notice: r.notice,
      })),
    onSuccess: ({ record_sheet: record }) => client.setQueryData(["my-activity", String(activityId)], record),
  });
}

// POST /api/v1/my/activities/:id/carpooling/contact : le relais anonyme par e-mail.
export function useContacterPassenger(activityId: number) {
  return useMutation<string, Error, { participant_id: number; message: string }>({
    mutationFn: (body) => api<{ notice: string }>(`/my/activities/${activityId}/carpooling/contact`, { method: "POST", body: body }).then((r) => r.notice),
  });
}

// Les gestes du formateur (dépôt, retrait, album). Ils servent la fiche et
// l'Espace formateur : `cle` est la requête à relire après le geste.
export type Upload = { files: File[]; session_id: string; name: string; onProgress?: (fraction: number) => void };

function useTrainerAction<V, R>(key: readonly unknown[], call: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation<R, Error, V>({
    mutationFn: call,
    // Rendre la promesse garde le geste « en cours » jusqu'à la relecture.
    onSuccess: () => client.invalidateQueries({ queryKey: key }),
  });
}

export function useDropDocuments(activityId: number, key: readonly unknown[]) {
  return useTrainerAction(key, async ({ files, session_id, name, onProgress }: Upload) => {
    const characters: string[] = [];
    for (const [i, f] of files.entries())
      characters.push(await sendFile(f, { hubId: null, usage: "training_document", progress: (x) => onProgress?.((i + x) / files.length) }));
    return api<{ count: number; notice: string }>(`/my/activities/${activityId}/documents`, {
      method: "POST",
      body: { files: characters, session_id: session_id || null, name },
    });
  });
}

export function useRemoveDocument(activityId: number, key: readonly unknown[]) {
  return useTrainerAction(key, (documentId: number) => api<{ notice: string }>(`/my/activities/${activityId}/documents/${documentId}`, { method: "DELETE" }));
}

export function useAlbumSession(activityId: number, key: readonly unknown[]) {
  return useTrainerAction(key, ({ sessionId, url }: { sessionId: number; url: string }) =>
    api<{ notice: string }>(`/my/activities/${activityId}/sessions/${sessionId}/album`, { method: "PATCH", body: { photo_album_url: url } }),
  );
}
