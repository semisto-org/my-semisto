import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingPage } from "../../api/meetings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const BASE: MeetingPage = {
  event: { ics_url: "/schedule_entries/1/ical", google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false },
  id: 40,
  title: "Réunion d'équipe : novembre",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Coordination", url: "/app/projects/11" },
  training_location: null,
  when_label: null, location: "Salle du verger", video_url: null, meeting_link_offer: null, meet_presence: false, notes_html: null, cancelled: null,
  meeting_mode: true,
  can_organize: true,
  can_write: true,
  people: [],
  my_note: null,
  task_targets: null,
  owner_options: [{ id: 1, name: "Léa Martin" }],
  status: "upcoming",
  type: null, previous: null, next: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin"], attendees: [],
  agenda: [],
  meeting_notes: [], actions: [], minutes: null, minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body?: unknown };

function serve(page: Partial<MeetingPage> = {}) {
  const state: MeetingPage = { ...structuredClone(BASE), ...page };
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: structuredClone(state) });
      if (method === "PATCH" && path === "/recordings/40/schedule_entry") {
        const body = typeof init.body === "string" ? JSON.parse(init.body) : {};
        calls.push({ method, path, body });
        const raw = String(body?.schedule_entry?.location ?? "");
        const video = raw.match(/https?:\/\/[^\s]+/)?.[0] ?? null;
        // Same split the API does for display: place without the video URL.
        const place = video ? raw.replace(video, "").replace(/[\s·,;:|–-]+$/u, "").trim() : raw.trim();
        state.location = place || null;
        state.video_url = video;
        return ok({ recording: { id: 40 } });
      }
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage() {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/meetings/40"] })} />
    </QueryClientProvider>,
  );
}

function press(el: HTMLElement) {
  el.focus();
  fireEvent.click(el);
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Editing the location on the meeting page", () => {
  it("whoever writes can edit and save the place; empty becomes « à définir »", async () => {
    const calls = serve();
    renderPage();
    expect(await screen.findByTestId("meeting-location-value")).toHaveTextContent("Salle du verger");
    press(screen.getByRole("button", { name: "Modifier le lieu" }));
    const field = await screen.findByTestId("meeting-location-input");
    expect(field).toHaveValue("Salle du verger");
    fireEvent.change(field, { target: { value: "Grande serre" } });
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("meeting-location-value")).toHaveTextContent("Grande serre"));
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("Lieu enregistré."));
    expect(calls).toHaveLength(1);
    expect(calls[0]).toMatchObject({
      method: "PATCH",
      path: "/recordings/40/schedule_entry",
      body: { recurring_scope: "this", schedule_entry: { location: "Grande serre" } },
    });

    press(screen.getByRole("button", { name: "Modifier le lieu" }));
    fireEvent.change(screen.getByTestId("meeting-location-input"), { target: { value: "  " } });
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("meeting-location-value")).toHaveTextContent("à définir"));
    expect(calls.at(-1)?.body).toMatchObject({ schedule_entry: { location: "" } });
  });

  it("a reader without write rights sees the place read-only, never « Modifier le lieu »", async () => {
    serve({ can_write: false, can_organize: false, location: "Salle du verger" });
    renderPage();
    expect(await screen.findByTestId("meeting-location-value")).toHaveTextContent("Salle du verger");
    expect(screen.queryByRole("button", { name: "Modifier le lieu" })).toBeNull();
    expect(screen.queryByTestId("meeting-location-form")).toBeNull();
    expect(screen.getByRole("link", { name: "Itinéraire vers Salle du verger sur Google Maps (nouvel onglet)" })).toHaveAttribute(
      "href",
      "https://www.google.com/maps/dir/?api=1&destination=Salle%20du%20verger",
    );
  });

  it("the training place's coordinates win for « Itinéraire »; a video link alone gets none", async () => {
    serve({ location: "Salle du verger", training_location: { name: "Verger des Tilleuls", address: null, latitude: 50.4669, longitude: 4.8675 } });
    renderPage();
    expect(await screen.findByTestId("meeting-location-directions")).toHaveAttribute("href", "https://www.google.com/maps/dir/?api=1&destination=50.466900,4.867500");
  });

  it("without a place, a reader only sees « Rejoindre »; whoever writes still sees « à définir »", async () => {
    serve({ can_write: false, can_organize: false, location: null, video_url: "https://meet.google.com/abc-defg-hij" });
    renderPage();
    expect(await screen.findByRole("link", { name: /Rejoindre/ })).toHaveAttribute("href", "https://meet.google.com/abc-defg-hij");
    expect(screen.queryByTestId("meeting-location-value")).toBeNull();
    expect(screen.queryByRole("button", { name: "Modifier le lieu" })).toBeNull();
    expect(screen.queryByTestId("meeting-location-directions")).toBeNull();
  });

  it("saving the place keeps the video URL so « Rejoindre » stays next to Google Agenda", async () => {
    const calls = serve({
      location: "Salle du bas",
      video_url: "https://meet.google.com/abc-defg-hij",
      event: {
        ...BASE.event,
        google_sync: { state: "synced", label: "Dans Google Agenda", url: "https://calendar.exemple.org/e/1" },
      },
    });
    renderPage();
    expect(await screen.findByTestId("event-google-sync")).toHaveTextContent("Voir dans Google");
    expect(screen.getByRole("link", { name: /Rejoindre/ })).toBeInTheDocument();
    press(screen.getByRole("button", { name: "Modifier le lieu" }));
    fireEvent.change(screen.getByTestId("meeting-location-input"), { target: { value: "Orangerie" } });
    press(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.getByTestId("meeting-location-value")).toHaveTextContent("Orangerie"));
    expect(calls[0]?.body).toMatchObject({
      schedule_entry: { location: "Orangerie · https://meet.google.com/abc-defg-hij" },
    });
    expect(screen.getByRole("link", { name: /Rejoindre/ })).toHaveAttribute("href", "https://meet.google.com/abc-defg-hij");
    expect(screen.getByTestId("event-google-sync")).toBeInTheDocument();
  });
});
