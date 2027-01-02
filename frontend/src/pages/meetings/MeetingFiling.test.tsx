import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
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
    can_move: true, archived: false, can_archive: true, notified: ["Tom Exemple"],
  },
};


type Call = { url: string; method: string; body?: string };

const PROJECTS = [
  { id: 1, name: "Agenda du hub" },
  { id: 12, name: "Verger commun" },
  { id: 13, name: "Potager des écoles" },
  { id: 14, name: "Mare pédagogique" },
];

// A small server holding one event: a write answers 200 and `apres` is what the page reads next.
function stub(meeting: MeetingPage, answers: Record<string, [number, unknown]> = {}, projects: { id: number; name: string }[] = PROJECTS) {
  const calls: Call[] = [];
  let read = meeting;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: typeof init?.body === "string" ? init.body : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      const key = `${method} ${path}`;
      if (key === "GET /my/meetings/40") return ok({ meeting: read });
      if (key === "GET /my/meetings/40/move_targets") return ok({ projects: projects });
      const r = answers[key];
      if (!r) return ok({ error: { code: "not_found" } }, 404);
      if (r[0] === 200) read = r[1] as MeetingPage;
      return ok(r[0] === 200 ? { ok: true } : r[1], r[0]);
    }),
  );
  return { calls };
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const withIt = (e: Partial<MeetingPage["event"]>, extra: Partial<MeetingPage> = {}): MeetingPage => ({ ...BASE, ...extra, event: { ...BASE.event, ...e } });

async function openMenu() {
  fireEvent.click(await screen.findByTestId("meeting-organisation-trigger"));
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Le menu ··· (Organisation + Rangement) de la fiche d'événement (v2)", () => {
  it("n'offre plus de renvoi vers la v1", async () => {
    stub(BASE);
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByTestId("meeting-v1")).toBeNull();
    expect(screen.getByTestId("meeting-organisation-trigger")).toBeInTheDocument();
    expect(screen.queryByTestId("meeting-rangement-trigger")).toBeNull();
    expect(screen.queryByTestId("meeting-notified")).toBeNull();
    expect(screen.queryByRole("button", { name: /copier/i })).toBeNull();
  });

  it("propose l'Agenda du hub en tête de la liste des projets", async () => {
    stub(BASE);
    renderPage("/events/40");
    await openMenu();
    fireEvent.click(await screen.findByTestId("meeting-move"));
    const field = await screen.findByRole("combobox", { name: "Destination" });
    fireEvent.focus(field);
    fireEvent.click(field);
    const options = await screen.findAllByRole("option");
    expect(options.map((o) => o.textContent).filter((t) => t && t !== "Choisir une équipe ou une activité")[0]).toBe("Agenda du hub");
  });

  it("dit qu'aucun projet ne peut accueillir l'événement quand la liste est vide", async () => {
    stub(BASE, {}, []);
    renderPage("/events/40");
    await openMenu();
    fireEvent.click(await screen.findByTestId("meeting-move"));
    expect(await screen.findByTestId("meeting-move-empty")).toHaveTextContent("Aucune autre équipe ni activité ne peut accueillir l'événement");
  });

  it("déplace l'événement vers un projet choisi dans une liste qu'on cherche, après confirmation", async () => {
    const { calls } = stub(BASE, { "PATCH /my/meetings/40/move": [200, withIt({}, { project: { id: 13, name: "Potager des écoles", url: "/app/projects/13" } })] });
    renderPage("/events/40");
    await openMenu();
    fireEvent.click(await screen.findByTestId("meeting-move"));
    const field = await screen.findByRole("combobox", { name: "Destination" });
    fireEvent.change(field, { target: { value: "potager" } });
    fireEvent.click(await screen.findByRole("option", { name: "Potager des écoles" }));
    const confirmation = await screen.findByTestId("meeting-move-confirm");
    expect(confirmation).toHaveTextContent("Déplacer l'événement vers « Potager des écoles » ?");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Oui, déplacer" }));
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement est déplacé vers Potager des écoles."));
    const writing = calls.find((c) => c.method === "PATCH");
    expect(writing?.url).toBe("/api/v1/my/meetings/40/move");
    expect(JSON.parse(writing?.body ?? "{}")).toEqual({ target_project_id: 13 });
    expect(screen.getByTestId("meeting-facts")).not.toHaveTextContent("Projet");
    expect(screen.queryByRole("link", { name: "Potager des écoles" })).toBeNull();
    expect(screen.queryByTestId("meeting-move-panel")).toBeNull();
  });

  it("dit pourquoi un déplacement est refusé et garde le panneau ouvert", async () => {
    stub(BASE, { "PATCH /my/meetings/40/move": [422, { error: { code: "target_project_not_found" } }] });
    renderPage("/events/40");
    await openMenu();
    fireEvent.click(await screen.findByTestId("meeting-move"));
    fireEvent.change(await screen.findByRole("combobox", { name: "Destination" }), { target: { value: "verger" } });
    fireEvent.click(await screen.findByRole("option", { name: "Verger commun" }));
    fireEvent.click(within(await screen.findByTestId("meeting-move-confirm")).getByRole("button", { name: "Oui, déplacer" }));
    expect(await screen.findByTestId("meeting-alert")).toHaveTextContent("Ce projet ne peut pas accueillir l'événement");
    expect(screen.getByTestId("meeting-move-panel")).toBeInTheDocument();
  });

  it("archive puis désarchive, en annonçant le résultat", async () => {
    const { calls } = stub(BASE, {
      "POST /recordings/40/archive": [200, withIt({ archived: true })],
      "POST /recordings/40/restore": [200, BASE],
    });
    renderPage("/events/40");
    await openMenu();
    fireEvent.click(await screen.findByRole("menuitem", { name: "Archiver" }));
    expect(await screen.findByTestId("meeting-archived")).toHaveTextContent("Cet événement est archivé.");
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement est archivé."));
    await openMenu();
    fireEvent.click(await screen.findByRole("menuitem", { name: "Désarchiver" }));
    await waitFor(() => expect(screen.queryByTestId("meeting-archived")).toBeNull());
    expect(calls.filter((c) => c.method === "POST").map((c) => c.url)).toEqual(["/api/v1/recordings/40/archive", "/api/v1/recordings/40/restore"]);
  });

  it("regroupe Organisation et Rangement sous un seul ···, sans second déclencheur", async () => {
    stub(BASE);
    renderPage("/events/40");
    await openMenu();
    const menu = screen.getByRole("menu", { name: "Organisation et rangement" });
    expect(within(menu).getByText("Organisation")).toBeInTheDocument();
    expect(within(menu).getByText("Rangement")).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Modifier" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Déplacer vers une autre équipe ou activité…" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Archiver" })).toBeInTheDocument();
    expect(within(menu).queryByRole("menuitem", { name: /démarrer/i })).toBeNull();
    expect(within(menu).queryByTestId("meeting-spotlight")).toBeNull();
    expect(within(menu).queryByTestId("meeting-close-comments")).toBeNull();
    expect(screen.queryByTestId("meeting-rangement-trigger")).toBeNull();
  });

  it("n'offre aucun de ces gestes à qui ne fait que lire le projet", async () => {
    stub(withIt({ can_move: false, can_archive: false, can_delete: false, notified: [] }, { can_write: false }));
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByTestId("meeting-organisation")).toBeNull();
    expect(screen.queryByTestId("meeting-notified")).toBeNull();
  });

  it("ne renvoie plus rien vers la v1 pendant la réunion", async () => {
    stub(withIt({}, { meeting_mode: true, status: "running", started_at: new Date().toISOString() }));
    renderPage("/meetings/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByTestId("meeting-v1")).toBeNull();
    expect(screen.queryByTestId("meeting-projection-link")).toBeNull();
  });
});
