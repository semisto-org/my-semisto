import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, render, screen } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { BATTEMENT_MS, RELEVE_SANS_DIRECT_MS, type MeetingPage } from "../../api/meetings";
import { remplacerConsommateur, type Rappels } from "../../lib/cable";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { retenirVueReunion } from "./vue/VueReunion";

// These tests read the page's own running layout; the full-screen meeting
// view (« Vue réunion ») has its own tests in vue/.
beforeEach(() => [39, 40, 41].forEach((id) => retenirVueReunion(id, false)));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const BASE: MeetingPage = {
  id: 40,
  title: "Chantier participatif",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Chantiers", url: "/app/projects/11" },
  when_label: "samedi 12 décembre 2026, 9 h 00 à 16 h 00",
  location: "Le verger",
  training_location: null,
  video_url: null,
  meeting_link_offer: null,
  meet_presence: false,
  notes_html: "<div>Prévoir des bottes.</div>",
  cancelled: null,
  meeting_mode: false,
  can_organize: false,
  can_write: true,
  owner_options: [],
  people: [],
  status: null,
  type: null,
  previous: null,
  next: null,
  organizers: [],
  participants: [],
  attendees: [],
  agenda: [],
  meeting_notes: [],
  actions: [],
  my_note: null,
  task_targets: null,
  minutes: null,
  minutes_gestures: null,
  creator: "Léa Martin", created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
  event: {
    ics_url: "/schedule_entries/40/ical",
    google_sync: { state: "synced", label: "Dans Google Agenda", url: "https://calendar.exemple.org/e/1" },
    page: null,
    can_create_page: true,
    registrations: { form: true, open: true, status_label: "Inscriptions ouvertes", count: 3, url: "/app/events/40/registrations?hub=1" },
    logistics: null,
    can_cancel: false,
    can_reinstate: false,
    can_resync_google: false,
  },
};

// La page relit la réunion à chaque signal du serveur (`MeetingChannel`).
function stub(lire: () => MeetingPage) {
  let lectures = 0;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.replace(/^\/api\/v1/, "") === "/my/meetings/40") {
        lectures += 1;
        return ok({ meeting: lire() });
      }
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { lectures: () => lectures };
}

function fauxDirect() {
  const abonnements: { identifiant: Record<string, unknown>; rappels: Rappels; ferme: boolean; dits: string[] }[] = [];
  remplacerConsommateur({
    abonner(identifiant, rappels) {
      const a = { identifiant, rappels, ferme: false, dits: [] as string[] };
      abonnements.push(a);
      return { fermer: () => { a.ferme = true; }, dire: (action: string) => { a.dits.push(action); } };
    },
  });
  return abonnements;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  remplacerConsommateur({ abonner: () => ({ fermer: () => {} }) });
});

const A_VENIR: MeetingPage = {
  ...BASE,
  title: "Réunion d'équipe : décembre",
  meeting_mode: true,
  status: "upcoming",
  agenda: [
    { id: 1, kind: "point", title: "Budget", duration_minutes: 25, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null },
  ],
  event: { ...BASE.event, registrations: null, google_sync: null },
};

const DEMARREE: MeetingPage = {
  ...A_VENIR,
  starts_at: new Date().toISOString(),
  status: "running",
  started_at: new Date(Date.now() - 5 * 60000).toISOString(),
  planned_minutes: 60,
  agenda: [{ ...A_VENIR.agenda[0]!, state: "current", current_since: new Date().toISOString() }],
};

describe("Réunion › en direct", () => {
  it("s'abonne au direct de la réunion et relit la page quand l'organisateur la démarre", async () => {
    const abonnements = fauxDirect();
    let serveur = A_VENIR;
    const { lectures } = stub(() => serveur);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    expect(await screen.findByText("À venir")).toBeInTheDocument();
    const direct = abonnements.find((a) => a.identifiant.channel === "MeetingChannel");
    expect(direct?.identifiant).toEqual({ channel: "MeetingChannel", recording_id: 40 });
    const avant = lectures();

    // Ailleurs, l'organisateur démarre : le serveur envoie le signal.
    serveur = DEMARREE;
    act(() => direct!.rappels.recu({ type: "changed" }));
    // L'interface de la réunion en cours : la pastille de date du bandeau, plus d'« À venir ».
    expect(await screen.findByTestId("meeting-date-chip")).toBeInTheDocument();
    expect(screen.queryByText("À venir")).toBeNull();
    expect(lectures()).toBe(avant + 1);
  });

  it("relit après une coupure, pas à la première connexion", async () => {
    const abonnements = fauxDirect();
    const { lectures } = stub(() => A_VENIR);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await screen.findByText("À venir");
    const direct = abonnements.find((a) => a.identifiant.channel === "MeetingChannel")!;
    const avant = lectures();
    act(() => direct.rappels.connecte?.());
    await new Promise((r) => setTimeout(r, 50));
    expect(lectures()).toBe(avant);

    act(() => direct.rappels.deconnecte?.());
    act(() => direct.rappels.connecte?.());
    await vi.waitFor(() => expect(lectures()).toBe(avant + 1));
  });

  // Michael, 2026-12-21 : le direct ne marchait pas « parfaitement ».
  it("bat la présence toutes les 15 s tant que la page est ouverte, et se tait en partant", async () => {
    const abonnements = fauxDirect();
    stub(() => DEMARREE);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    const vue = render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await screen.findByTestId("meeting-date-chip");
    const presence = abonnements.find((a) => a.identifiant.channel === "MeetingPresenceChannel");
    expect(presence?.identifiant).toEqual({ channel: "MeetingPresenceChannel", recording_id: 40 });
    vi.useFakeTimers();
    try {
      act(() => presence!.rappels.connecte?.());
      act(() => vi.advanceTimersByTime(BATTEMENT_MS * 2));
      expect(presence!.dits).toEqual(["beat", "beat"]);
      // Websocket tombée : on ne bat pas dans le vide.
      act(() => presence!.rappels.deconnecte?.());
      act(() => vi.advanceTimersByTime(BATTEMENT_MS * 2));
      expect(presence!.dits).toHaveLength(2);
    } finally {
      vi.useRealTimers();
    }
    vue.unmount();
    expect(presence!.ferme).toBe(true);
  });

  it("ne bat pas sur une réunion terminée", async () => {
    const abonnements = fauxDirect();
    stub(() => ({ ...DEMARREE, status: "ended", agenda: [{ ...DEMARREE.agenda[0]!, state: "covered", current_since: null }] }));
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await vi.waitFor(() => expect(abonnements.some((a) => a.identifiant.channel === "MeetingChannel")).toBe(true));
    await new Promise((r) => setTimeout(r, 50));
    expect(abonnements.some((a) => a.identifiant.channel === "MeetingPresenceChannel" && !a.ferme)).toBe(false);
  });

  it("relit toute seule toutes les 15 s tant que la websocket est tombée", async () => {
    const abonnements = fauxDirect();
    const { lectures } = stub(() => A_VENIR);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await screen.findByText("À venir");
    const direct = abonnements.find((a) => a.identifiant.channel === "MeetingChannel")!;
    act(() => direct.rappels.connecte?.());
    const avant = lectures();
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      act(() => direct.rappels.deconnecte?.());
      await act(async () => {
        await vi.advanceTimersByTimeAsync(RELEVE_SANS_DIRECT_MS);
      });
      await vi.waitFor(() => expect(lectures()).toBe(avant + 1));
      // Le direct revient : une relecture (le signal perdu), puis plus de relevé.
      act(() => direct.rappels.connecte?.());
      await vi.waitFor(() => expect(lectures()).toBe(avant + 2));
      await act(async () => {
        await vi.advanceTimersByTimeAsync(RELEVE_SANS_DIRECT_MS * 2);
      });
      expect(lectures()).toBe(avant + 2);
    } finally {
      vi.useRealTimers();
    }
  });
});
