import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { ApiError, api } from "./client";
import type { SharedProgram } from "./academyProgram";
import { envoyerFichier } from "./envoiDirect";

// GET /api/v1/my/activities (app/models/member_activities_screen.rb) : « Mes
// activités » de l'Espace Membre, ce que lit l'écran v1 /my/academy, pour MA
// fiche membre, tous mes hubs (aucun X-Hub-Id). Les libellés (statut, dates,
// compteurs) arrivent écrits par le serveur, dans les clés i18n de la v1.

export type CarteActivite = {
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

export type SectionActivites = { key: "ongoing" | "upcoming" | "past"; label: string; color: string; activities: CarteActivite[] };

export type MesActivites = { trainer_space: string | null; whatsapp_url: string; sections: SectionActivites[] };

export function useMesActivites() {
  return useQuery<MesActivites>({
    queryKey: ["my-activities"],
    queryFn: ({ signal }) => api<{ member_activities: MesActivites }>("/my/activities", { signal }).then((r) => r.member_activities),
  });
}

// GET /api/v1/my/activities/:id (app/models/member_activity_screen.rb) : la
// fiche d'une activité, ce que lit l'écran v1 /my/academy/:id. Une activité
// qui ne m'est pas accessible répond 404.

export type DocumentActivite = { id: number; name: string; meta: string | null; date: string | null; download_url: string | null };

export type InfosPratiques = {
  locations: { name: string; address: string | null }[];
  day_program_html?: string | null;
  meals_html: string | null;
  accommodation_html: string | null;
  packing: string[];
};

// Mon avis sur une session (ISC-270) : rien (pas inscrit·e, ou session pas
// encore commencée), le formulaire, ou l'avis donné, qui ne se modifie plus.
export type AvisSession = { state: "open" } | { state: "done"; rating: number; would_recommend: boolean | null; comment: string | null };

type CorpsSession = {
  notes_html: string | null;
  practical: InfosPratiques | null;
  album_url: string | null;
  // Le lien tel qu'enregistré, pour le formulaire du formateur ; null sans `trainer_tools`.
  album_input: string | null;
  documents: DocumentActivite[];
  feedback: AvisSession | null;
};

export type SessionVedette = CorpsSession & {
  id: number;
  state: "past" | "ongoing" | "upcoming" | "undated" | "cancelled";
  eyebrow: string;
  countdown: string | null;
  heading: string;
  dates: string | null;
  rdv: string | null;
};

export type SessionFrise = CorpsSession & {
  id: number;
  index: number;
  topic: string;
  dates: string;
  state: SessionVedette["state"];
  pill: { key: "cancelled" | "past" | "next" | "upcoming"; label: string };
};

export type StatutCovoiturage = "none" | "seeking" | "offering";

export type Passager = { id: number; first_name: string; place: string; contactable: boolean };

// Le covoiturage d'un·e inscrit·e (v1 `academy/_carpooling`) : mon trajet, et
// les listes anonymisées des autres (prénom et lieu de départ, jamais d'adresse).
export type Covoiturage = {
  can_act: boolean;
  mine: {
    place: string;
    status: { key: StatutCovoiturage; label: string; color: string };
    city: string;
    postal_code: string;
    country: string;
  };
  options: { key: StatutCovoiturage; label: string; color: string }[];
  countries: { code: string; label: string }[];
  drivers: { title: string; riders: Passager[] };
  seekers: { title: string; riders: Passager[] };
};

// Le formateur qui lit la fiche (formateur ET non inscrit) : dépôt, retrait, album.
export type OutilsFormateur = { max_bytes: number; sessions: { id: number; label: string }[] };

export type FicheActivite = {
  id: number;
  trainer_space: string | null;
  name: string;
  eyebrow: string;
  album_url: string | null;
  progress: { label: string; percent: number } | null;
  registration: { state: string; label: string; amounts: string | null } | null;
  featured: SessionVedette | null;
  sessions: SessionFrise[];
  // The day-by-day programme, once the team shares it.
  program?: SharedProgram | null;
  general_documents: DocumentActivite[];
  documents_empty: boolean;
  carpooling: Covoiturage | null;
  trainer_tools: OutilsFormateur | null;
  participants: { name: string; email: string | null; phone: string | null }[] | null;
  whatsapp_url: string;
  v1_href: string;
};

export function useFicheActivite(id: string | undefined) {
  return useQuery<FicheActivite>({
    queryKey: ["my-activity", id],
    enabled: !!id,
    queryFn: ({ signal }) =>
      api<{ member_activity: FicheActivite }>(`/my/activities/${encodeURIComponent(id ?? "")}`, { signal }).then((r) => r.member_activity),
  });
}

// POST /api/v1/my/activities/:id/sessions/:session_id/feedback : la fiche relue
// revient avec la réponse ; un refus porte son code et sa phrase (`message`).
export type NouvelAvis = { sessionId: number; rating: number; would_recommend: boolean; comment: string };

export function useDonnerAvis(activityId: number) {
  const client = useQueryClient();
  return useMutation<{ fiche: FicheActivite; notice: string }, Error, NouvelAvis>({
    mutationFn: ({ sessionId, ...corps }) =>
      api<{ member_activity: FicheActivite; notice: string }>(`/my/activities/${activityId}/sessions/${sessionId}/feedback`, {
        method: "POST",
        body: corps,
      }).then((r) => ({ fiche: r.member_activity, notice: r.notice })),
    onSuccess: ({ fiche }) => client.setQueryData(["my-activity", String(activityId)], fiche),
    // Un avis déjà donné (409, depuis un autre onglet) : la fiche relue montre l'avis rendu.
    onError: (err) => {
      if (err instanceof ApiError && err.status === 409) void client.invalidateQueries({ queryKey: ["my-activity", String(activityId)] });
    },
  });
}

// PATCH /api/v1/my/activities/:id/carpooling : mon trajet ; la fiche relue revient.
export type MonTrajet = { carpooling: StatutCovoiturage; departure_city: string; departure_postal_code: string; departure_country: string };

export function useMonTrajet(activityId: number) {
  const client = useQueryClient();
  return useMutation<{ fiche: FicheActivite; notice: string }, Error, MonTrajet>({
    mutationFn: (corps) =>
      api<{ member_activity: FicheActivite; notice: string }>(`/my/activities/${activityId}/carpooling`, { method: "PATCH", body: corps }).then((r) => ({
        fiche: r.member_activity,
        notice: r.notice,
      })),
    onSuccess: ({ fiche }) => client.setQueryData(["my-activity", String(activityId)], fiche),
  });
}

// POST /api/v1/my/activities/:id/carpooling/contact : le relais anonyme par e-mail.
export function useContacterPassager(activityId: number) {
  return useMutation<string, Error, { participant_id: number; message: string }>({
    mutationFn: (corps) => api<{ notice: string }>(`/my/activities/${activityId}/carpooling/contact`, { method: "POST", body: corps }).then((r) => r.notice),
  });
}

// Les gestes du formateur (dépôt, retrait, album). Ils servent la fiche et
// l'Espace formateur : `cle` est la requête à relire après le geste.
export type Depot = { files: File[]; session_id: string; name: string; onProgress?: (fraction: number) => void };

function useGesteFormateur<V, R>(cle: readonly unknown[], appel: (v: V) => Promise<R>) {
  const client = useQueryClient();
  return useMutation<R, Error, V>({
    mutationFn: appel,
    // Rendre la promesse garde le geste « en cours » jusqu'à la relecture.
    onSuccess: () => client.invalidateQueries({ queryKey: cle }),
  });
}

export function useDeposerDocuments(activityId: number, cle: readonly unknown[]) {
  return useGesteFormateur(cle, async ({ files, session_id, name, onProgress }: Depot) => {
    const signes: string[] = [];
    for (const [i, f] of files.entries())
      signes.push(await envoyerFichier(f, { hubId: null, usage: "training_document", progres: (x) => onProgress?.((i + x) / files.length) }));
    return api<{ count: number; notice: string }>(`/my/activities/${activityId}/documents`, {
      method: "POST",
      body: { files: signes, session_id: session_id || null, name },
    });
  });
}

export function useRetirerDocument(activityId: number, cle: readonly unknown[]) {
  return useGesteFormateur(cle, (documentId: number) => api<{ notice: string }>(`/my/activities/${activityId}/documents/${documentId}`, { method: "DELETE" }));
}

export function useAlbumSession(activityId: number, cle: readonly unknown[]) {
  return useGesteFormateur(cle, ({ sessionId, url }: { sessionId: number; url: string }) =>
    api<{ notice: string }>(`/my/activities/${activityId}/sessions/${sessionId}/album`, { method: "PATCH", body: { photo_album_url: url } }),
  );
}
