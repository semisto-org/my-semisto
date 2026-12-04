import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingPage } from "../../api/meetings";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const EVENT: MeetingPage = {
  id: 40,
  title: "Chantier participatif",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Chantiers", url: "/app/projets/11" },
  when_label: "Samedi 12 décembre 2026, 9 h 00 à 16 h 00",
  location: "Le verger",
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
  creator: "Léa Martin", recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], comments_closed: false, can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
  event: {
    ics_url: "/schedule_entries/40/ical",
    google_sync: { state: "synced", label: "Dans Google Agenda", url: "https://calendar.exemple.org/e/1" },
    page: null,
    can_create_page: true,
    registrations: { form: true, open: true, status_label: "Inscriptions ouvertes", count: 3, url: "/app/events/40/registrations?hub=1" },
  },
};

type Appel = { url: string; method: string };

function stub(meeting: MeetingPage, ecritures: Record<string, unknown> = {}) {
  const calls: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      if (method !== "GET") return chemin in ecritures ? ok(ecritures[chemin], 201) : ok({ error: { code: "not_found" } }, 404);
      if (chemin === "/my/meetings/40") return ok({ meeting });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls };
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("La fiche d'un événement (v2)", () => {
  it("se lit comme un événement : fil d'Ariane, .ics, Google Agenda, inscriptions", async () => {
    stub(EVENT);
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    const ariane = screen.getByRole("navigation", { name: /fil d'ariane/i });
    expect(ariane).toHaveTextContent("Agenda");
    expect(ariane).not.toHaveTextContent("Réunions");
    expect(screen.getByRole("link", { name: "Ajouter à mon agenda (.ics)" })).toHaveAttribute("href", "/schedule_entries/40/ical");
    expect(screen.getByTestId("event-google-sync")).toHaveTextContent("Google Agenda : Dans Google Agenda");
    expect(screen.getByTestId("event-registrations")).toHaveTextContent("Inscriptions ouvertes · 3 inscriptions");
    expect(screen.getByRole("link", { name: "Voir les inscriptions" })).toHaveAttribute("href", "/events/40/registrations?hub=1");
    expect(screen.getByTestId("meeting-v1")).toHaveTextContent("Pour pointer des heures ou passer en mode réunion");
  });

  it("créer la page de l'événement ouvre son éditeur", async () => {
    const { calls } = stub(EVENT, { "/recordings/40/page": { recording: { id: 77 } } });
    const router = renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Créer la page de l'événement" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/11/documents/document/77/modifier"));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/recordings/40/page")).toBe(true);
  });

  it("une page existante s'ouvre ; ouvrir les inscriptions mène au pointage", async () => {
    const { calls } = stub(
      { ...EVENT, event: { ...EVENT.event, page: { id: 77, title: "Page", url: "/app/projets/11/documents/document/77" }, can_create_page: false, registrations: { form: false, can_open: true } } },
      { "/my/events/40/registration_form": { notice: "ok" } },
    );
    const router = renderPage("/events/40");
    expect(await screen.findByRole("link", { name: "Ouvrir la page de l'événement" })).toHaveAttribute("href", "/projets/11/documents/document/77");
    fireEvent.click(screen.getByRole("button", { name: "Ouvrir les inscriptions publiques" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/events/40/registrations"));
    expect(calls.some((c) => c.method === "POST" && c.url === "/api/v1/my/events/40/registration_form")).toBe(true);
  });

  it("un lecteur du projet : ni inscriptions, ni création de page", async () => {
    stub({ ...EVENT, can_write: false, event: { ...EVENT.event, can_create_page: false, registrations: null, google_sync: null } });
    renderPage("/events/40");
    expect(await screen.findByRole("link", { name: "Ajouter à mon agenda (.ics)" })).toBeInTheDocument();
    expect(screen.queryByTestId("event-registrations")).toBeNull();
    expect(screen.queryByRole("button", { name: "Ouvrir les inscriptions publiques" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Créer la page de l'événement" })).toBeNull();
    expect(screen.queryByTestId("event-google-sync")).toBeNull();
  });

  it("un événement inconnu le dit comme un événement", async () => {
    stub(EVENT);
    renderPage("/events/41");
    expect(await screen.findByText("Cet événement est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });
});
