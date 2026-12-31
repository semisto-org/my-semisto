import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, render, screen } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { BEAT_MS, STATEMENT_WITHOUT_DIRECT_MS, type MeetingPage } from "../../api/meetings";
import { replaceConsumer, type Reminders } from "../../lib/cable";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { retainMeetingView } from "./view/MeetingView";

// These tests read the page's own running layout; the full-screen meeting
// view (« Vue réunion ») has its own tests in vue/.
beforeEach(() => [39, 40, 41].forEach((id) => retainMeetingView(id, false)));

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
function stub(read: () => MeetingPage) {
  let readings = 0;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.replace(/^\/api\/v1/, "") === "/my/meetings/40") {
        readings += 1;
        return ok({ meeting: read() });
      }
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { readings: () => readings };
}

function falseDirect() {
  const subscriptions: { identifier: Record<string, unknown>; reminders: Reminders; closed: boolean; dits: string[] }[] = [];
  replaceConsumer({
    subscribe(identifier, reminders) {
      const a = { identifier, reminders: reminders, closed: false, dits: [] as string[] };
      subscriptions.push(a);
      return { close: () => { a.closed = true; }, say: (action: string) => { a.dits.push(action); } };
    },
  });
  return subscriptions;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
  replaceConsumer({ subscribe: () => ({ close: () => {} }) });
});

const UPCOMING: MeetingPage = {
  ...BASE,
  title: "Réunion d'équipe : décembre",
  meeting_mode: true,
  status: "upcoming",
  agenda: [
    { id: 1, kind: "point", title: "Budget", duration_minutes: 25, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null },
  ],
  event: { ...BASE.event, registrations: null, google_sync: null },
};

const STARTED: MeetingPage = {
  ...UPCOMING,
  starts_at: new Date().toISOString(),
  status: "running",
  started_at: new Date(Date.now() - 5 * 60000).toISOString(),
  planned_minutes: 60,
  agenda: [{ ...UPCOMING.agenda[0]!, state: "current", current_since: new Date().toISOString() }],
};

describe("Réunion › en direct", () => {
  it("s'abonne au direct de la réunion et relit la page quand l'organisateur la démarre", async () => {
    const subscriptions = falseDirect();
    let server = UPCOMING;
    const { readings } = stub(() => server);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    expect(await screen.findByText("À venir")).toBeInTheDocument();
    const direct = subscriptions.find((a) => a.identifier.channel === "MeetingChannel");
    expect(direct?.identifier).toEqual({ channel: "MeetingChannel", recording_id: 40 });
    const before = readings();

    // Ailleurs, l'organisateur démarre : le serveur envoie le signal.
    server = STARTED;
    act(() => direct!.reminders.received({ type: "changed" }));
    // L'interface de la réunion en cours : la pastille de date du bandeau, plus d'« À venir ».
    expect(await screen.findByTestId("meeting-date-chip")).toBeInTheDocument();
    expect(screen.queryByText("À venir")).toBeNull();
    expect(readings()).toBe(before + 1);
  });

  it("relit après une coupure, pas à la première connexion", async () => {
    const subscriptions = falseDirect();
    const { readings } = stub(() => UPCOMING);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await screen.findByText("À venir");
    const direct = subscriptions.find((a) => a.identifier.channel === "MeetingChannel")!;
    const before = readings();
    act(() => direct.reminders.connecte?.());
    await new Promise((r) => setTimeout(r, 50));
    expect(readings()).toBe(before);

    act(() => direct.reminders.disconnected?.());
    act(() => direct.reminders.connecte?.());
    await vi.waitFor(() => expect(readings()).toBe(before + 1));
  });

  // Michael, 2026-12-21 : le direct ne marchait pas « parfaitement ».
  it("bat la présence toutes les 15 s tant que la page est ouverte, et se tait en partant", async () => {
    const subscriptions = falseDirect();
    stub(() => STARTED);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    const view = render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await screen.findByTestId("meeting-date-chip");
    const presence = subscriptions.find((a) => a.identifier.channel === "MeetingPresenceChannel");
    expect(presence?.identifier).toEqual({ channel: "MeetingPresenceChannel", recording_id: 40 });
    vi.useFakeTimers();
    try {
      act(() => presence!.reminders.connecte?.());
      act(() => vi.advanceTimersByTime(BEAT_MS * 2));
      expect(presence!.dits).toEqual(["beat", "beat"]);
      // Websocket tombée : on ne bat pas dans le vide.
      act(() => presence!.reminders.disconnected?.());
      act(() => vi.advanceTimersByTime(BEAT_MS * 2));
      expect(presence!.dits).toHaveLength(2);
    } finally {
      vi.useRealTimers();
    }
    view.unmount();
    expect(presence!.closed).toBe(true);
  });

  it("ne bat pas sur une réunion terminée", async () => {
    const subscriptions = falseDirect();
    stub(() => ({ ...STARTED, status: "ended", agenda: [{ ...STARTED.agenda[0]!, state: "covered", current_since: null }] }));
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await vi.waitFor(() => expect(subscriptions.some((a) => a.identifier.channel === "MeetingChannel")).toBe(true));
    await new Promise((r) => setTimeout(r, 50));
    expect(subscriptions.some((a) => a.identifier.channel === "MeetingPresenceChannel" && !a.closed)).toBe(false);
  });

  it("relit toute seule toutes les 15 s tant que la websocket est tombée", async () => {
    const subscriptions = falseDirect();
    const { readings } = stub(() => UPCOMING);
    const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await screen.findByText("À venir");
    const direct = subscriptions.find((a) => a.identifier.channel === "MeetingChannel")!;
    act(() => direct.reminders.connecte?.());
    const before = readings();
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      act(() => direct.reminders.disconnected?.());
      await act(async () => {
        await vi.advanceTimersByTimeAsync(STATEMENT_WITHOUT_DIRECT_MS);
      });
      await vi.waitFor(() => expect(readings()).toBe(before + 1));
      // Le direct revient : une relecture (le signal perdu), puis plus de relevé.
      act(() => direct.reminders.connecte?.());
      await vi.waitFor(() => expect(readings()).toBe(before + 2));
      await act(async () => {
        await vi.advanceTimersByTimeAsync(STATEMENT_WITHOUT_DIRECT_MS * 2);
      });
      expect(readings()).toBe(before + 2);
    } finally {
      vi.useRealTimers();
    }
  });
});
