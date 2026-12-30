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
  when_label: null, location: "Salle du verger", video_url: null, meeting_link_offer: { available: true }, meet_presence: false, notes_html: null, cancelled: null,
  meeting_mode: true,
  can_organize: false,
  can_write: true,
  people: [],
  my_note: null,
  task_targets: null,
  owner_options: [{ id: 1, name: "Léa Martin" }, { id: 2, name: "Tom Exemple" }],
  status: "upcoming",
  type: null, previous: null, next: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin", "Tom Exemple"], attendees: [],
  agenda: [],
  meeting_notes: [], actions: [], minutes: null, minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

// A small server: the page reads the meeting; « Obtenir un lien Google Meet »
// puts the room's address in the place, or is refused with `refus`.
function serve(page: Partial<MeetingPage> = {}, refusal: [number, string] | null = null) {
  const state: MeetingPage = { ...structuredClone(BASE), ...page };
  const posts: string[] = [];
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
      if (method === "GET" && path === "/my/meetings/40/meet_presence") {
        posts.push(path);
        return ok({ meet_presence: { count: 3 } });
      }
      if (method === "POST" && path === "/recordings/40/meeting_link") {
        posts.push(path);
        if (refusal) return ok({ error: { code: refusal[1] } }, refusal[0]);
        state.video_url = "https://meet.google.com/abc-defg-hij";
        state.meeting_link_offer = null;
        return ok({});
      }
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return posts;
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

// Le presse-papiers seul : remplacer tout `navigator` éteindrait `onLine`, et
// le client de requêtes se croirait hors ligne.
function presse(clipboard: { writeText: (t: string) => Promise<void> }) {
  Object.defineProperty(navigator, "clipboard", { value: clipboard, configurable: true });
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("The Google Meet link", () => {
  it("a participant who is not an organizer gets the link on demand; « Rejoindre » takes its place and the focus", async () => {
    const posts = serve();
    renderPage();
    const button = await screen.findByRole("button", { name: "Obtenir un lien Google Meet" });
    expect(posts).toEqual([]); // never automatic
    press(button);
    const join = await screen.findByRole("link", { name: /Rejoindre/ });
    expect(join).toHaveAttribute("href", "https://meet.google.com/abc-defg-hij");
    await waitFor(() => expect(join).toHaveFocus());
    // The announcement can land a tick after the focus moves: wait for it rather than race it.
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("Lien Google Meet créé et posé dans le lieu."));
    expect(screen.queryByRole("button", { name: "Obtenir un lien Google Meet" })).toBeNull();
    expect(posts).toEqual(["/recordings/40/meeting_link"]);
  });

  it("Google not connected yet: no button, the reason in words", async () => {
    const posts = serve({ meeting_link_offer: { available: false }, location: null });
    renderPage();
    expect(await screen.findByTestId("meeting-link-unavailable")).toHaveTextContent("Visio Google pas encore branchée : colle ton lien dans le lieu");
    expect(screen.queryByRole("button", { name: "Obtenir un lien Google Meet" })).toBeNull();
    expect(posts).toEqual([]);
  });

  it("no offer, no button (a link already there, a cancelled or ended event)", async () => {
    serve({ meeting_link_offer: null });
    renderPage();
    expect(await screen.findByTestId("meeting-location-value")).toHaveTextContent("Salle du verger");
    expect(screen.queryByRole("button", { name: "Obtenir un lien Google Meet" })).toBeNull();
    expect(screen.queryByTestId("meeting-link-unavailable")).toBeNull();
  });

  it("a refusal from Google is said in an alert that takes the focus; the button stays", async () => {
    serve({}, [502, "google_meet_error"]);
    renderPage();
    press(await screen.findByRole("button", { name: "Obtenir un lien Google Meet" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Google n'a pas pu créer la salle de visio.");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(screen.getByRole("button", { name: "Obtenir un lien Google Meet" })).toBeInTheDocument();
  });

  it("« Copier le lien » next to « Rejoindre » copies the visio link and says so", async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    presse({ writeText });
    serve({ video_url: "https://meet.google.com/abc-defg-hij", meeting_link_offer: null });
    renderPage();
    const copy = await screen.findByTestId("meeting-copy-join");
    expect(copy).toHaveAccessibleName("Copier le lien de la visio");
    press(copy);
    await waitFor(() => expect(writeText).toHaveBeenCalledWith("https://meet.google.com/abc-defg-hij"));
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("Lien de la visio copié."));
  });

  it("a refused copy gives the link in words, in an alert", async () => {
    presse({ writeText: vi.fn().mockRejectedValue(new Error("non")) });
    serve({ video_url: "https://meet.google.com/abc-defg-hij", meeting_link_offer: null });
    renderPage();
    const copy = await screen.findByTestId("meeting-copy-join");
    expect(copy).toHaveAccessibleName("Copier le lien de la visio");
    press(copy);
    expect(await screen.findByRole("alert")).toHaveTextContent("La copie n'a pas abouti : le lien de la visio est https://meet.google.com/abc-defg-hij");
  });

  it("« N en ligne » is read only during the slot of a Google Meet meeting", async () => {
    const read = serve({ video_url: "https://meet.google.com/abc-defg-hij", meeting_link_offer: null, meet_presence: true });
    renderPage();
    expect(await screen.findByTestId("meet-presence-count")).toHaveTextContent("3 en ligne dans la visio Google Meet");
    expect(read).toEqual(["/my/meetings/40/meet_presence"]);
    cleanup();

    const no = serve({ video_url: "https://meet.google.com/abc-defg-hij", meeting_link_offer: null, meet_presence: false });
    renderPage();
    await screen.findByRole("link", { name: /Rejoindre/ });
    expect(screen.queryByTestId("meet-presence-count")).toBeNull();
    expect(no).toEqual([]);
  });
});
