import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { MeetingPage } from "../../../api/meetings";
import { answerEmptyTableOfContents } from "../../../test/emptyTableOfContents";

// pdf.js ne tourne pas sous jsdom : le rendu et le compte des pages sont simulés.
vi.mock("./pdf", () => ({
  countPages: vi.fn().mockResolvedValue(3),
  drawPage: vi.fn().mockResolvedValue({ largeur: 160, height: 90 }),
  openPdf: vi.fn(),
}));
vi.mock("../../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../../api/directUpload")>()),
  sendFile: vi.fn().mockResolvedValue("signe-1"),
}));

// La vue réunion en cours (Michael, 2026-12-17) : plein écran par défaut,
// ordre du jour à gauche, le point au centre, « Une tâche à ajouter » à
// droite, le tiroir en bas, et « Terminer » qui ouvre l'écran de clôture.

beforeEach(() => sessionStorage.clear());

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

const EVENT: MeetingPage = {
  ...BASE,
  title: "Réunion d'équipe : décembre",
  meeting_mode: true,
  can_organize: true,
  status: "running",
  started_at: new Date(Date.now() - 42 * 60000).toISOString(),
  planned_minutes: 120,
  agenda: [
    { id: 1, kind: "point", title: "Budget", duration_minutes: 25, owner: null, owner_id: null, state: "current", current_since: new Date(Date.now() - 20 * 60000).toISOString(), description_html: null, note_html: null },
    { id: 2, kind: "point", title: "Verger", duration_minutes: 30, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null },
  ],
  event: { ...BASE.event, registrations: null, google_sync: null, can_toggle_meeting_mode: true, meeting_data: true, can_delete: true, in_series: false },
};


const RUNNING: MeetingPage = {
  ...EVENT,
  people: [
    { id: 1, name: "Léa Martin" },
    { id: 2, name: "Tom Exemple" },
  ],
  organizers: ["Léa Martin"],
  participants: ["Léa Martin", "Tom Exemple"],
  starts_at: new Date(Date.now() - 30 * 60000).toISOString(),
  actions: [
    { id: 7, body: "Commander les piquets", assignees: ["Tom Exemple"], assignee_ids: [2], added_by: "Léa Martin", state: "todo_open", carried: false, todo: { location: "Chantiers · Réunion d'équipe", list_id: 3, url: null, to_file: true }, no_access: null },
  ],
  minutes_gestures: { can_request: true, by_hand: false } as MeetingPage["minutes_gestures"],
};

type Call = { url: string; method: string; body?: string };

function stub(meeting: MeetingPage) {
  const calls: Call[] = [];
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
      if (method === "POST" && /^\/todosets\/\d+\/todolists$/.test(path)) return ok({ recording: { id: 91 } }, 201);
      if (method !== "GET") return ok({}, 201);
      if (path === "/my/meetings/40") return ok({ meeting });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls };
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("La vue réunion en cours", () => {
  it("s'ouvre en plein écran sur le point en cours, avec la suite à gauche", async () => {
    stub(RUNNING);
    renderPage();
    const view = await screen.findByTestId("meeting-focus-view");
    expect(within(view).getByRole("heading", { level: 1, name: "Réunion d'équipe : décembre" })).toBeInTheDocument();
    expect(within(view).getByTestId("focus-point-title")).toHaveTextContent("Budget");
    expect(within(view).getByTestId("focus-eyebrow")).toHaveTextContent("Point 1 sur 2 · en cours");
    expect(within(view).getByTestId("focus-progress")).toHaveTextContent("Point 1 sur 2");
    expect(within(view).getByTestId("focus-agenda-list")).toHaveTextContent("Verger");
    expect(within(view).getAllByTestId("focus-chrono").length).toBeGreaterThan(0);
  });

  it("« Traité » termine le point en cours", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    fireEvent.click(await screen.findByTestId("focus-done"));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/recordings/40/current_agenda_item/finish"))).toBe(true));
  });

  it("ajoute une tâche, pour moi par défaut, et le tiroir la compte", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    expect(await screen.findByTestId("focus-drawer-tasks")).toHaveTextContent("1 tâche");
    fireEvent.change(screen.getByLabelText("Quoi"), { target: { value: "Réserver la salle" } });
    fireEvent.click(screen.getByTestId("focus-task-add"));
    await waitFor(() => {
      const sending = calls.find((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_actions"));
      expect(sending).toBeDefined();
      expect(JSON.parse(sending?.body ?? "{}")).toMatchObject({ body: "Réserver la salle", assignee_ids: [1] });
    });
  });

  it("refuse une tâche vide en le disant", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    fireEvent.click(await screen.findByTestId("focus-task-add"));
    expect(await screen.findByText("Écris d'abord la tâche.")).toBeInTheDocument();
    expect(calls.some((c) => c.method === "POST")).toBe(false);
  });

  it("le tiroir liste les tâches, avec leurs personnes", async () => {
    stub(RUNNING);
    renderPage();
    const drawer = await screen.findByTestId("focus-drawer");
    fireEvent.click(within(drawer).getAllByRole("button", { expanded: false })[0]!);
    expect(within(drawer).getByTestId("focus-drawer-task")).toHaveTextContent("Commander les piquets");
    expect(within(drawer).getByTestId("focus-drawer-task")).toHaveTextContent("Tom Exemple");
  });

  it("« Terminer » ouvre la clôture, qui termine et demande le compte rendu", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    fireEvent.click(await screen.findByTestId("focus-end"));
    const closing = await screen.findByTestId("focus-closing");
    expect(within(closing).getByText("Points non traités")).toBeInTheDocument();
    expect(within(closing).getByText("Commander les piquets")).toBeInTheDocument();
    fireEvent.click(within(closing).getByTestId("focus-closing-confirm"));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_end"))).toBe(true));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/recordings/40/minutes"))).toBe(true));
  });

  it("se quitte pour la page de l'événement, et y revient", async () => {
    stub(RUNNING);
    renderPage();
    fireEvent.click(await screen.findByTestId("focus-leave"));
    await waitFor(() => expect(screen.queryByTestId("meeting-focus-view")).not.toBeInTheDocument());
    fireEvent.click(await screen.findByTestId("meeting-focus-back"));
    expect(await screen.findByTestId("meeting-focus-view")).toBeInTheDocument();
  });

  it("n'offre ni « Terminer » ni « Traité » à qui n'organise pas", async () => {
    stub({ ...RUNNING, can_organize: false });
    renderPage();
    await screen.findByTestId("meeting-focus-view");
    expect(screen.queryByTestId("focus-end")).not.toBeInTheDocument();
    expect(screen.queryByTestId("focus-done")).not.toBeInTheDocument();
  });
});

describe("Les décisions de la réunion", () => {
  const WITH_DECISION: MeetingPage = {
    ...RUNNING,
    decisions: [{ id: 5, subject: "Budget plants", outcome: "On garde 1 200 euros.", created_by: "Léa Martin", created_at: new Date().toISOString() }],
  };

  it("consigne une décision avec son sujet et ce qu'on a tranché", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    fireEvent.change(await screen.findByLabelText("Sujet de la décision"), { target: { value: "Date du chantier" } });
    fireEvent.change(screen.getByLabelText("Ce qu'on a tranché"), { target: { value: "Le 14 mars." } });
    fireEvent.click(screen.getByTestId("focus-decision-add"));
    await waitFor(() => {
      const sending = calls.find((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_decisions"));
      expect(JSON.parse(sending?.body ?? "{}")).toMatchObject({ subject: "Date du chantier", outcome: "Le 14 mars." });
    });
  });

  it("refuse une décision sans sujet en le disant", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    fireEvent.click(await screen.findByTestId("focus-decision-add"));
    expect(await screen.findByText("Écris d'abord le sujet de la décision.")).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("meeting_decisions"))).toBe(false);
  });

  it("le tiroir montre les décisions en cartes, modifiables et supprimables", async () => {
    const { calls } = stub(WITH_DECISION);
    renderPage();
    expect(await screen.findByTestId("focus-drawer-decisions")).toHaveTextContent("1 décision");
    const drawer = screen.getByTestId("focus-drawer");
    fireEvent.click(within(drawer).getAllByRole("button", { expanded: false })[0]!);
    const card = await within(drawer).findByTestId("focus-decision-card");
    expect(card).toHaveTextContent("Décidé");
    expect(card).toHaveTextContent("On garde 1 200 euros.");

    fireEvent.click(within(card).getByRole("button", { name: /Modifier/ }));
    fireEvent.change(within(card).getByLabelText("Ce qu'on a tranché"), { target: { value: "On garde 1 500 euros." } });
    fireEvent.click(within(card).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => {
      const sending = calls.find((c) => c.method === "PATCH" && c.url.endsWith("/recordings/40/meeting_decisions/5"));
      expect(JSON.parse(sending?.body ?? "{}")).toMatchObject({ subject: "Budget plants", outcome: "On garde 1 500 euros." });
    });

    const card2 = await within(drawer).findByTestId("focus-decision-card");
    await waitFor(() => expect(within(card2).getByRole("button", { name: /Supprimer/ })).toBeInTheDocument());
    fireEvent.click(within(card2).getByRole("button", { name: /Supprimer/ }));
    fireEvent.click(within(card2).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(calls.some((c) => c.method === "DELETE" && c.url.endsWith("/recordings/40/meeting_decisions/5"))).toBe(true));
  });
});

describe("Les slides du point", () => {
  const DECK = {
    id: 9, kind: "pdf" as const, label: "ecosysteme.pdf", count: 12,
    files: [{ name: "ecosysteme.pdf", url: "/rails/active_storage/blobs/x/ecosysteme.pdf" }],
    uploaded_by: "Léa", current_index: 2, moved_by: "Tom", moved_by_id: 2, projector: null, projector_id: null, updated_at: null,
  };
  const WITH_SLIDES: MeetingPage = { ...RUNNING, agenda: RUNNING.agenda.map((p) => (p.id === 1 ? { ...p, slides: DECK } : p)) };

  it("le point montre ses slides, et « Afficher les slides » ouvre la vue 2/3 + 1/3", async () => {
    stub(WITH_SLIDES);
    renderPage();
    const card = await screen.findByTestId("slides-card");
    expect(card).toHaveTextContent("Slides du point");
    expect(card).toHaveTextContent("ecosysteme.pdf · 12 slides · ajoutées par Léa");
    fireEvent.click(within(card).getByTestId("slides-open"));
    const view = await screen.findByTestId("slides-view");
    expect(within(view).getByTestId("slides-counter")).toHaveTextContent("3 / 12");
    expect(within(view).getByTestId("slides-mover")).toHaveTextContent("Tom a affiché la slide 3");
    expect(within(view).getByRole("tab", { name: /Tâches/ })).toHaveTextContent("1");
    fireEvent.click(within(view).getByTestId("slides-close"));
    expect(screen.queryByTestId("slides-view")).toBeNull();
  });

  it("la flèche avance la slide de toute la réunion", async () => {
    const { calls } = stub(WITH_SLIDES);
    renderPage();
    fireEvent.click(await screen.findByTestId("slides-open"));
    await screen.findByTestId("slides-view");
    fireEvent.keyDown(window, { key: "ArrowRight" });
    await waitFor(() => {
      const sending = calls.find((c) => c.method === "PATCH" && c.url.endsWith("/recordings/40/agenda_items/1/slides/position"));
      expect(JSON.parse(sending?.body ?? "{}")).toEqual({ index: 3 });
    });
    expect(screen.getByTestId("slides-counter")).toHaveTextContent("4 / 12");
  });

  it("« Projeter » ouvre l'écran projeté et le dit à la réunion", async () => {
    const open = vi.fn().mockReturnValue(null);
    vi.stubGlobal("open", open);
    const { calls } = stub(WITH_SLIDES);
    renderPage();
    fireEvent.click(await screen.findByTestId("slides-open"));
    fireEvent.click(await screen.findByTestId("slides-project"));
    await waitFor(() => expect(calls.some((c) => c.method === "PUT" && c.url.endsWith("/recordings/40/agenda_items/1/slides/projection"))).toBe(true));
    expect(open).toHaveBeenCalledWith("/app/meetings/40/projection?item=1", "semisto-projection", expect.any(String));
  });

  it("joint un PDF à un point qui n'a pas de slides", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    expect(await screen.findByTestId("slides-add")).toHaveTextContent("Joindre des slides");
    const pdf = new File(["%PDF-1.4"], "plan.pdf", { type: "application/pdf" });
    fireEvent.change(screen.getByTestId("slides-input"), { target: { files: [pdf] } });
    await waitFor(() => {
      const sending = calls.find((c) => c.method === "PUT" && c.url.endsWith("/recordings/40/agenda_items/1/slides"));
      expect(JSON.parse(sending?.body ?? "{}")).toEqual({ signed_ids: ["signe-1"], page_count: 3 });
    });
  });

  it("refuse ce qui n'est ni un PDF ni des images", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    await screen.findByTestId("slides-add");
    fireEvent.change(screen.getByTestId("slides-input"), { target: { files: [new File(["x"], "notes.txt", { type: "text/plain" })] } });
    expect(await screen.findByText("Les slides sont un PDF ou des images (PNG, JPEG, WebP).")).toBeInTheDocument();
    expect(calls.some((c) => c.url.includes("/slides"))).toBe(false);
  });
  it("« Qui » montre les participants, les autres derrière un lien", async () => {
    stub({ ...RUNNING, people: [...RUNNING.people, { id: 3, name: "Zoé Exemple" }], participant_ids: [1, 2] });
    renderPage();
    const who = await screen.findByTestId("focus-task-people");
    expect(within(who).queryByText("Zoé")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Afficher 1 autre personne" }));
    expect(within(who).getByText("Zoé")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Masquer les autres personnes" }));
    expect(within(who).queryByText("Zoé")).toBeNull();
  });

  describe("« Ranger » une tâche", () => {
    const FILE: MeetingPage = {
      ...RUNNING,
      task_targets: {
        projects: [],
        list_projects: [],
        lists: [{ id: 30, label: "Pépinière · Semis de printemps" }],
        collective_lists: [
          { id: 50, title: "Grange", open_count: 4 },
          { id: 51, title: "Éco-système", open_count: 1 },
        ],
        collective_todoset_id: 60,
      },
    };

    const open = async () => {
      const drawer = await screen.findByTestId("focus-drawer");
      fireEvent.click(within(drawer).getAllByRole("button", { expanded: false })[0]!);
      fireEvent.click(within(drawer).getByRole("button", { name: "Ranger « Commander les piquets »" }));
      return screen.getByTestId("focus-file-menu");
    };

    it("n'offre que les listes du collectif, et range dans celle choisie", async () => {
      const { calls } = stub(FILE);
      renderPage();
      const menu = await open();
      expect(within(menu).getByText("Ranger dans une liste")).toBeInTheDocument();
      expect(within(within(menu).getByTestId("file-collective")).getByRole("button", { name: "Grange" })).not.toHaveTextContent("tâches");
      expect(within(menu).queryByText("Semis de printemps")).toBeNull();
      fireEvent.change(within(menu).getByLabelText("Chercher une liste"), { target: { value: "eco" } });
      expect(within(menu).queryByRole("button", { name: /Grange/ })).toBeNull();
      fireEvent.click(within(menu).getByRole("button", { name: /Éco-système/ }));
      await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))).toBe(true));
      const call = calls.find((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))!;
      expect(JSON.parse(call.body!)).toMatchObject({ todolist_recording_id: 51 });
      expect(await screen.findByText("« Commander les piquets » est rangée dans Tâches · Éco-système.")).toBeInTheDocument();
    });

    it("offers the Academy activities first: the task joins the one list of the activity", async () => {
      const { calls } = stub({ ...FILE, task_targets: { ...FILE.task_targets!, activities: [{ id: 71, name: "Taille des fruitiers", from: "2027-03-20" }] } });
      renderPage();
      const menu = await open();
      fireEvent.click(within(within(menu).getByTestId("file-activities")).getByRole("button", { name: /Taille des fruitiers/ }));
      await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))).toBe(true));
      expect(JSON.parse(calls.find((c) => c.method === "PATCH" && c.url.endsWith("/todo"))!.body!)).toEqual({ project_id: 71 });
      expect(await screen.findByText("« Commander les piquets » est rangée dans la liste de Taille des fruitiers.")).toBeInTheDocument();
    });

    it("« + Nouvelle liste… » crée la liste dans le collectif puis y range la tâche", async () => {
      const { calls } = stub(FILE);
      renderPage();
      const menu = await open();
      fireEvent.click(within(menu).getByRole("button", { name: "+ Nouvelle liste…" }));
      fireEvent.change(within(menu).getByLabelText("Nom de la nouvelle liste"), { target: { value: "Outils" } });
      fireEvent.click(within(menu).getByRole("button", { name: "Créer et ranger" }));
      await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))).toBe(true));
      expect(calls.find((c) => c.url.endsWith("/todosets/60/todolists"))?.body).toContain("Outils");
      expect(JSON.parse(calls.find((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))!.body!)).toMatchObject({ todolist_recording_id: 91 });
    });
  });
});
