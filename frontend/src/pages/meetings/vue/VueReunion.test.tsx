import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../../app/App";
import type { MeetingPage } from "../../../api/meetings";
import { repondreSommaireVide } from "../../../test/sommaireVide";

// pdf.js ne tourne pas sous jsdom : le rendu et le compte des pages sont simulés.
vi.mock("./pdf", () => ({
  compterPages: vi.fn().mockResolvedValue(3),
  dessinerPage: vi.fn().mockResolvedValue({ largeur: 160, hauteur: 90 }),
  ouvrirPdf: vi.fn(),
}));
vi.mock("../../../api/envoiDirect", async (original) => ({
  ...(await original<typeof import("../../../api/envoiDirect")>()),
  envoyerFichier: vi.fn().mockResolvedValue("signe-1"),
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
    { id: 7, body: "Commander les piquets", assignees: ["Tom Exemple"], assignee_ids: [2], added_by: "Léa Martin", state: "todo_open", carried: false, todo: { location: "Chantiers · Réunion d'équipe", list_id: 3, url: null, in_meeting_list: true }, no_access: null },
  ],
  minutes_gestures: { can_request: true, by_hand: false } as MeetingPage["minutes_gestures"],
};

type Appel = { url: string; method: string; body?: string };

function stub(meeting: MeetingPage) {
  const calls: Appel[] = [];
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
      if (method === "POST" && /^\/todosets\/\d+\/todolists$/.test(chemin)) return ok({ recording: { id: 91 } }, 201);
      if (method !== "GET") return ok({}, 201);
      if (chemin === "/my/meetings/40") return ok({ meeting });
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
    const vue = await screen.findByTestId("meeting-focus-view");
    expect(within(vue).getByRole("heading", { level: 1, name: "Réunion d'équipe : décembre" })).toBeInTheDocument();
    expect(within(vue).getByTestId("focus-point-title")).toHaveTextContent("Budget");
    expect(within(vue).getByTestId("focus-eyebrow")).toHaveTextContent("Point 1 sur 2 · en cours");
    expect(within(vue).getByTestId("focus-progress")).toHaveTextContent("Point 1 sur 2");
    expect(within(vue).getByTestId("focus-agenda-list")).toHaveTextContent("Verger");
    expect(within(vue).getAllByTestId("focus-chrono").length).toBeGreaterThan(0);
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
      const envoi = calls.find((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_actions"));
      expect(envoi).toBeDefined();
      expect(JSON.parse(envoi?.body ?? "{}")).toMatchObject({ body: "Réserver la salle", assignee_ids: [1] });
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
    const tiroir = await screen.findByTestId("focus-drawer");
    fireEvent.click(within(tiroir).getAllByRole("button", { expanded: false })[0]!);
    expect(within(tiroir).getByTestId("focus-drawer-task")).toHaveTextContent("Commander les piquets");
    expect(within(tiroir).getByTestId("focus-drawer-task")).toHaveTextContent("Tom Exemple");
  });

  it("« Terminer » ouvre la clôture, qui termine et demande le compte rendu", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    fireEvent.click(await screen.findByTestId("focus-end"));
    const cloture = await screen.findByTestId("focus-closing");
    expect(within(cloture).getByText("Points non traités")).toBeInTheDocument();
    expect(within(cloture).getByText("Commander les piquets")).toBeInTheDocument();
    fireEvent.click(within(cloture).getByTestId("focus-closing-confirm"));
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
  const AVEC_DECISION: MeetingPage = {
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
      const envoi = calls.find((c) => c.method === "POST" && c.url.endsWith("/recordings/40/meeting_decisions"));
      expect(JSON.parse(envoi?.body ?? "{}")).toMatchObject({ subject: "Date du chantier", outcome: "Le 14 mars." });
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
    const { calls } = stub(AVEC_DECISION);
    renderPage();
    expect(await screen.findByTestId("focus-drawer-decisions")).toHaveTextContent("1 décision");
    const tiroir = screen.getByTestId("focus-drawer");
    fireEvent.click(within(tiroir).getAllByRole("button", { expanded: false })[0]!);
    const carte = await within(tiroir).findByTestId("focus-decision-card");
    expect(carte).toHaveTextContent("Décidé");
    expect(carte).toHaveTextContent("On garde 1 200 euros.");

    fireEvent.click(within(carte).getByRole("button", { name: /Modifier/ }));
    fireEvent.change(within(carte).getByLabelText("Ce qu'on a tranché"), { target: { value: "On garde 1 500 euros." } });
    fireEvent.click(within(carte).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => {
      const envoi = calls.find((c) => c.method === "PATCH" && c.url.endsWith("/recordings/40/meeting_decisions/5"));
      expect(JSON.parse(envoi?.body ?? "{}")).toMatchObject({ subject: "Budget plants", outcome: "On garde 1 500 euros." });
    });

    const carte2 = await within(tiroir).findByTestId("focus-decision-card");
    await waitFor(() => expect(within(carte2).getByRole("button", { name: /Supprimer/ })).toBeInTheDocument());
    fireEvent.click(within(carte2).getByRole("button", { name: /Supprimer/ }));
    fireEvent.click(within(carte2).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(calls.some((c) => c.method === "DELETE" && c.url.endsWith("/recordings/40/meeting_decisions/5"))).toBe(true));
  });
});

describe("Les slides du point", () => {
  const DECK = {
    id: 9, kind: "pdf" as const, label: "ecosysteme.pdf", count: 12,
    files: [{ name: "ecosysteme.pdf", url: "/rails/active_storage/blobs/x/ecosysteme.pdf" }],
    uploaded_by: "Léa", current_index: 2, moved_by: "Tom", moved_by_id: 2, projector: null, projector_id: null, updated_at: null,
  };
  const AVEC_SLIDES: MeetingPage = { ...RUNNING, agenda: RUNNING.agenda.map((p) => (p.id === 1 ? { ...p, slides: DECK } : p)) };

  it("le point montre ses slides, et « Afficher les slides » ouvre la vue 2/3 + 1/3", async () => {
    stub(AVEC_SLIDES);
    renderPage();
    const carte = await screen.findByTestId("slides-card");
    expect(carte).toHaveTextContent("Slides du point");
    expect(carte).toHaveTextContent("ecosysteme.pdf · 12 slides · ajoutées par Léa");
    fireEvent.click(within(carte).getByTestId("slides-open"));
    const vue = await screen.findByTestId("slides-view");
    expect(within(vue).getByTestId("slides-counter")).toHaveTextContent("3 / 12");
    expect(within(vue).getByTestId("slides-mover")).toHaveTextContent("Tom a affiché la slide 3");
    expect(within(vue).getByRole("tab", { name: /Tâches/ })).toHaveTextContent("1");
    fireEvent.click(within(vue).getByTestId("slides-close"));
    expect(screen.queryByTestId("slides-view")).toBeNull();
  });

  it("la flèche avance la slide de toute la réunion", async () => {
    const { calls } = stub(AVEC_SLIDES);
    renderPage();
    fireEvent.click(await screen.findByTestId("slides-open"));
    await screen.findByTestId("slides-view");
    fireEvent.keyDown(window, { key: "ArrowRight" });
    await waitFor(() => {
      const envoi = calls.find((c) => c.method === "PATCH" && c.url.endsWith("/recordings/40/agenda_items/1/slides/position"));
      expect(JSON.parse(envoi?.body ?? "{}")).toEqual({ index: 3 });
    });
    expect(screen.getByTestId("slides-counter")).toHaveTextContent("4 / 12");
  });

  it("« Projeter » ouvre l'écran projeté et le dit à la réunion", async () => {
    const ouvrir = vi.fn().mockReturnValue(null);
    vi.stubGlobal("open", ouvrir);
    const { calls } = stub(AVEC_SLIDES);
    renderPage();
    fireEvent.click(await screen.findByTestId("slides-open"));
    fireEvent.click(await screen.findByTestId("slides-project"));
    await waitFor(() => expect(calls.some((c) => c.method === "PUT" && c.url.endsWith("/recordings/40/agenda_items/1/slides/projection"))).toBe(true));
    expect(ouvrir).toHaveBeenCalledWith("/app/meetings/40/projection?point=1", "semisto-projection", expect.any(String));
  });

  it("joint un PDF à un point qui n'a pas de slides", async () => {
    const { calls } = stub(RUNNING);
    renderPage();
    expect(await screen.findByTestId("slides-add")).toHaveTextContent("Joindre des slides");
    const pdf = new File(["%PDF-1.4"], "plan.pdf", { type: "application/pdf" });
    fireEvent.change(screen.getByTestId("slides-input"), { target: { files: [pdf] } });
    await waitFor(() => {
      const envoi = calls.find((c) => c.method === "PUT" && c.url.endsWith("/recordings/40/agenda_items/1/slides"));
      expect(JSON.parse(envoi?.body ?? "{}")).toEqual({ signed_ids: ["signe-1"], page_count: 3 });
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
    const qui = await screen.findByTestId("focus-task-people");
    expect(within(qui).queryByText("Zoé")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Afficher 1 autre personne" }));
    expect(within(qui).getByText("Zoé")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Masquer les autres personnes" }));
    expect(within(qui).queryByText("Zoé")).toBeNull();
  });

  describe("« Ranger » une tâche", () => {
    const RANGER: MeetingPage = {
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

    const ouvrir = async () => {
      const tiroir = await screen.findByTestId("focus-drawer");
      fireEvent.click(within(tiroir).getAllByRole("button", { expanded: false })[0]!);
      fireEvent.click(within(tiroir).getByRole("button", { name: "Ranger « Commander les piquets »" }));
      return screen.getByTestId("focus-file-menu");
    };

    it("n'offre que les listes du collectif, et range dans celle choisie", async () => {
      const { calls } = stub(RANGER);
      renderPage();
      const menu = await ouvrir();
      expect(within(menu).getByText("Ranger dans les tâches du collectif")).toBeInTheDocument();
      expect(within(within(menu).getByTestId("file-collective")).getByRole("button", { name: "Grange" })).not.toHaveTextContent("tâches");
      expect(within(menu).queryByText("Semis de printemps")).toBeNull();
      fireEvent.change(within(menu).getByLabelText("Chercher une liste"), { target: { value: "eco" } });
      expect(within(menu).queryByRole("button", { name: /Grange/ })).toBeNull();
      fireEvent.click(within(menu).getByRole("button", { name: /Éco-système/ }));
      await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))).toBe(true));
      const appel = calls.find((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))!;
      expect(JSON.parse(appel.body!)).toMatchObject({ todolist_recording_id: 51 });
      expect(await screen.findByText("« Commander les piquets » est rangée dans Tâches du collectif · Éco-système.")).toBeInTheDocument();
    });

    it("« + Nouvelle liste… » crée la liste dans le collectif puis y range la tâche", async () => {
      const { calls } = stub(RANGER);
      renderPage();
      const menu = await ouvrir();
      fireEvent.click(within(menu).getByRole("button", { name: "+ Nouvelle liste…" }));
      fireEvent.change(within(menu).getByLabelText("Nom de la nouvelle liste"), { target: { value: "Outils" } });
      fireEvent.click(within(menu).getByRole("button", { name: "Créer et ranger" }));
      await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))).toBe(true));
      expect(calls.find((c) => c.url.endsWith("/todosets/60/todolists"))?.body).toContain("Outils");
      expect(JSON.parse(calls.find((c) => c.method === "PATCH" && c.url.endsWith("/meeting_actions/7/todo"))!.body!)).toMatchObject({ todolist_recording_id: 91 });
    });
  });
});
