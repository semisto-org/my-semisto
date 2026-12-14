import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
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

const BASE: MeetingPage = {
  id: 40,
  title: "Chantier participatif",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Chantiers", url: "/app/projets/11" },
  when_label: "Samedi 12 décembre 2026, 9 h 00 à 16 h 00",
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
  creator: "Léa Martin", recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], comments_closed: false, can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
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
    can_move: true, archived: false, can_archive: true, spotlighted: false, can_spotlight: true, can_unspotlight: false, can_close_comments: true, notified: ["Tom Exemple"],
  },
};


type Appel = { url: string; method: string; body?: string };

const PROJETS = [
  { id: 1, name: "Agenda du hub" },
  { id: 12, name: "Verger commun" },
  { id: 13, name: "Potager des écoles" },
  { id: 14, name: "Mare pédagogique" },
];

// A small server holding one event: a write answers 200 and `apres` is what the page reads next.
function stub(meeting: MeetingPage, reponses: Record<string, [number, unknown]> = {}, projets: { id: number; name: string }[] = PROJETS) {
  const calls: Appel[] = [];
  let lue = meeting;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: typeof init?.body === "string" ? init.body : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^\/api\/v1/, "");
      const cle = `${method} ${chemin}`;
      if (cle === "GET /my/meetings/40") return ok({ meeting: lue });
      if (cle === "GET /my/meetings/40/move_targets") return ok({ projects: projets });
      const r = reponses[cle];
      if (!r) return ok({ error: { code: "not_found" } }, 404);
      if (r[0] === 200) lue = r[1] as MeetingPage;
      return ok(r[0] === 200 ? { ok: true } : r[1], r[0]);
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

const avec = (e: Partial<MeetingPage["event"]>, extra: Partial<MeetingPage> = {}): MeetingPage => ({ ...BASE, ...extra, event: { ...BASE.event, ...e } });

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Le menu de la fiche d'événement (v2) : déplacer, archiver, mettre en avant, clore", () => {
  it("n'offre plus de renvoi vers la v1 pour un événement, et dit qui a été prévenu", async () => {
    stub(BASE);
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByTestId("meeting-v1")).toBeNull();
    expect(screen.getByTestId("meeting-notified")).toHaveTextContent("Personnes prévenues : Tom Exemple.");
    expect(screen.queryByRole("button", { name: /copier/i })).toBeNull();
  });

  it("propose l'Agenda du hub en tête de la liste des projets", async () => {
    stub(BASE);
    renderPage("/events/40");
    fireEvent.click(await screen.findByTestId("meeting-move"));
    const champ = await screen.findByRole("combobox", { name: "Projet de destination" });
    fireEvent.focus(champ);
    fireEvent.click(champ);
    const options = await screen.findAllByRole("option");
    expect(options.map((o) => o.textContent).filter((t) => t && t !== "Choisir un projet")[0]).toBe("Agenda du hub");
  });

  it("dit qu'aucun projet ne peut accueillir l'événement quand la liste est vide", async () => {
    stub(BASE, {}, []);
    renderPage("/events/40");
    fireEvent.click(await screen.findByTestId("meeting-move"));
    expect(await screen.findByTestId("meeting-move-empty")).toHaveTextContent("Aucun autre projet ne peut accueillir l'événement");
  });

  it("déplace l'événement vers un projet choisi dans une liste qu'on cherche, après confirmation", async () => {
    const { calls } = stub(BASE, { "PATCH /my/meetings/40/move": [200, avec({}, { project: { id: 13, name: "Potager des écoles", url: "/app/projets/13" } })] });
    renderPage("/events/40");
    fireEvent.click(await screen.findByTestId("meeting-move"));
    const champ = await screen.findByRole("combobox", { name: "Projet de destination" });
    fireEvent.change(champ, { target: { value: "potager" } });
    fireEvent.click(await screen.findByRole("option", { name: "Potager des écoles" }));
    const confirmation = await screen.findByTestId("meeting-move-confirm");
    expect(confirmation).toHaveTextContent("Déplacer l'événement vers « Potager des écoles » ?");
    fireEvent.click(within(confirmation).getByRole("button", { name: "Oui, déplacer" }));
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement est déplacé vers Potager des écoles."));
    const ecriture = calls.find((c) => c.method === "PATCH");
    expect(ecriture?.url).toBe("/api/v1/my/meetings/40/move");
    expect(JSON.parse(ecriture?.body ?? "{}")).toEqual({ target_project_id: 13 });
    expect(await screen.findByRole("link", { name: "Potager des écoles" })).toHaveAttribute("href", "/projets/13");
    expect(screen.queryByTestId("meeting-move-panel")).toBeNull();
  });

  it("dit pourquoi un déplacement est refusé et garde le panneau ouvert", async () => {
    stub(BASE, { "PATCH /my/meetings/40/move": [422, { error: { code: "target_project_not_found" } }] });
    renderPage("/events/40");
    fireEvent.click(await screen.findByTestId("meeting-move"));
    fireEvent.change(await screen.findByRole("combobox", { name: "Projet de destination" }), { target: { value: "verger" } });
    fireEvent.click(await screen.findByRole("option", { name: "Verger commun" }));
    fireEvent.click(within(await screen.findByTestId("meeting-move-confirm")).getByRole("button", { name: "Oui, déplacer" }));
    expect(await screen.findByTestId("meeting-alert")).toHaveTextContent("Ce projet ne peut pas accueillir l'événement");
    expect(screen.getByTestId("meeting-move-panel")).toBeInTheDocument();
  });

  it("archive puis désarchive, en annonçant le résultat", async () => {
    const { calls } = stub(BASE, {
      "POST /recordings/40/archive": [200, avec({ archived: true, can_spotlight: false })],
      "POST /recordings/40/restore": [200, BASE],
    });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Archiver" }));
    expect(await screen.findByTestId("meeting-archived")).toHaveTextContent("Cet événement est archivé.");
    await waitFor(() => expect(screen.getByTestId("meeting-announce")).toHaveTextContent("L'événement est archivé."));
    fireEvent.click(await screen.findByRole("button", { name: "Désarchiver" }));
    await waitFor(() => expect(screen.queryByTestId("meeting-archived")).toBeNull());
    expect(calls.filter((c) => c.method === "POST").map((c) => c.url)).toEqual(["/api/v1/recordings/40/archive", "/api/v1/recordings/40/restore"]);
  });

  it("met en avant sur la page du projet, et retire la mise en avant", async () => {
    const { calls } = stub(BASE, {
      "POST /recordings/40/spotlight": [200, avec({ spotlighted: true, can_spotlight: false, can_unspotlight: true })],
      "DELETE /recordings/40/spotlight": [200, BASE],
    });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Mettre en avant sur la page du projet" }));
    fireEvent.click(await screen.findByRole("button", { name: "Ne plus mettre en avant" }));
    await screen.findByRole("button", { name: "Mettre en avant sur la page du projet" });
    expect(calls.filter((c) => c.method !== "GET").map((c) => `${c.method} ${c.url}`)).toEqual(["POST /api/v1/recordings/40/spotlight", "DELETE /api/v1/recordings/40/spotlight"]);
  });

  it("dit que le plafond de mises en avant est atteint", async () => {
    stub(BASE, { "POST /recordings/40/spotlight": [422, { error: { code: "spotlight_cap" } }] });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Mettre en avant sur la page du projet" }));
    expect(await screen.findByTestId("meeting-alert")).toHaveTextContent("Dix éléments sont déjà mis en avant");
  });

  it("clôt puis rouvre les commentaires", async () => {
    const { calls } = stub(BASE, {
      "POST /my/meetings/40/close_comments": [200, { ...BASE, comments_closed: true }],
      "POST /my/meetings/40/reopen_comments": [200, BASE],
    });
    renderPage("/events/40");
    fireEvent.click(await screen.findByRole("button", { name: "Clore les commentaires" }));
    expect(await screen.findByRole("button", { name: "Rouvrir les commentaires" })).toBeInTheDocument();
    expect(screen.getByText("La discussion est close : on ne peut plus commenter.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Rouvrir les commentaires" }));
    await screen.findByRole("button", { name: "Clore les commentaires" });
    expect(calls.filter((c) => c.method === "POST").map((c) => c.url)).toEqual(["/api/v1/my/meetings/40/close_comments", "/api/v1/my/meetings/40/reopen_comments"]);
  });

  it("n'offre aucun de ces gestes à qui ne fait que lire le projet", async () => {
    stub(avec({ can_move: false, can_archive: false, can_spotlight: false, can_unspotlight: false, can_close_comments: false, can_delete: false, notified: [] }, { can_write: false }));
    renderPage("/events/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    for (const t of ["meeting-move", "meeting-archive", "meeting-spotlight", "meeting-close-comments"]) expect(screen.queryByTestId(t)).toBeNull();
    expect(screen.getByTestId("meeting-notified")).toHaveTextContent("Personne n'a été prévenu.");
  });

  it("ne renvoie plus rien vers la v1 : le mur de projection s'ouvre d'ici pendant la réunion", async () => {
    stub(avec({}, { meeting_mode: true, status: "running", started_at: new Date().toISOString() }));
    renderPage("/meetings/40");
    expect(await screen.findByRole("heading", { level: 1, name: "Chantier participatif" })).toBeInTheDocument();
    expect(screen.queryByTestId("meeting-v1")).toBeNull();
    expect(screen.getByTestId("meeting-projection-link")).toHaveAttribute("href", "/app/meetings/40/projection");
  });
});
