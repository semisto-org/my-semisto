import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { GestesDuRecording } from "../../api/gestesDuRecording";
import type { RetrospectivePage, RetrospectivesPage } from "../../api/projectRetrospectives";
import { attendreFocus } from "../../test/attentes";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PROJECT = { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3, writable: true };
const BOARD = { id: 50, title: "Rétrospectives" };
const MEMBERS = [
  { id: 2, name: "Julie Exemple" },
  { id: 4, name: "Tom Dupont" },
];

const LIST: RetrospectivesPage = {
  project: PROJECT,
  board: BOARD,
  boards: [BOARD],
  retrospectives: [
    {
      id: 61,
      title: "Rétro de fin de projet",
      kind: "end_of_project",
      kind_label: "Fin de projet",
      held_on: "2026-12-10",
      held_on_label: "10 décembre 2026",
      facilitator: { id: 2, name: "Julie Exemple" },
      notes_count: 3,
      actions_count: 1,
      creator: "Tom Dupont",
      created_at: "2026-12-01T10:00:00.000+01:00",
    },
    {
      id: 60,
      title: "Rétro de suivi à 1 an",
      kind: "follow_up",
      kind_label: "Suivi",
      held_on: null,
      held_on_label: null,
      facilitator: null,
      notes_count: 0,
      actions_count: 0,
      creator: "Tom Dupont",
      created_at: "2026-11-01T10:00:00.000+01:00",
    },
  ],
  kinds: [
    { value: "end_of_project", label: "Fin de projet", default_title: "Rétro de fin de projet" },
    { value: "follow_up", label: "Suivi", default_title: "Rétro de suivi à 1 an" },
  ],
  default_held_on: "2026-12-10",
  members: MEMBERS,
};

const empty = (rows: string[], cols: string[]) => Object.fromEntries(rows.map((r) => [r, Object.fromEntries(cols.map((c) => [c, ""]))]));

const RETRO: RetrospectivePage = {
  project: PROJECT,
  board: BOARD,
  members: MEMBERS,
  retrospective: {
    ...LIST.retrospectives[0]!,
    steps: ["prep", "timeline", "aar", "kiss", "decisions", "follow"],
    project_sheet: { ...empty(["client", "client_type", "dates", "hours", "budget", "deliverables", "team"], ["planned", "actual"]), hours: { planned: "", actual: "42 h" } },
    client_rating: "4/5",
    client_liked: "",
    client_wished: "",
    key_moments: "",
    tensions: "",
    aar: empty(["time_budget", "expectations", "quality", "collaboration"], ["planned", "happened", "why", "lesson"]),
    checklist: { archive: false, templates: false, playbook: false, thanks: false, follow_up_visit: false },
    follow_up_on: null,
    follow_up_observations: { survival: "", ownership: "", differently: "" },
    notes: [],
    votes_left: 3,
    votes_per_person: 3,
    max_actions: 3,
    actions: [],
    comments: [],
    comments_closed: false,
    can_comment: true,
    boosts: [],
    can_boost: true,
    subscription: { sentence: "Personne n'est prévenu.", subscribers: [], subscribed: false, can_subscribe: true, candidates: [] },
    actions_list: null,
  },
};

const GESTES: GestesDuRecording = {
  recording_id: 61,
  writable: true,
  movable: true,
  copyable: true,
  spotlightable: false,
  spotlighted: false,
  unspotlightable: false,
  shareable: false,
  minutes_only: false,
  bookmarked: false,
  public_link: null,
  destinations: [{ id: 8, name: "Verger d'Erpent", hq: false }],
  notified: [],
  events: [{ id: 1, action: "created", actor: "Julie Exemple", created_at: "2026-12-01T10:00:00Z" }],
};

type Call = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub({
  list = LIST,
  retro = RETRO,
  refusal,
  gestes = GESTES,
}: { list?: RetrospectivesPage; retro?: RetrospectivePage; refusal?: { status: number; code: string }; gestes?: GestesDuRecording } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const headers = (init.headers ?? {}) as Record<string, string>;
      calls.push({ url, method, body: init.body ? JSON.parse(init.body as string) : undefined, hub: headers["X-Hub-Id"] });
      const json = (b: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(b), { status }));
      if (url.endsWith("/me")) return json(ME);
      if (method === "GET" && url.endsWith("/recordings/61/gestures")) return json(gestes);
      if (method !== "GET" && refusal) return json({ error: { code: refusal.code } }, refusal.status);
      if (url.endsWith("/recordings") && method === "POST") return json({ recording: { id: 62 } }, 201);
      if (url.match(/\/recordings\/\d+$/) && method === "PATCH") return json({ recording: { id: 61 } });
      if (url.match(/\/my\/projects\/7\/retrospectives(\?.*)?$/)) return json({ project_retrospectives: structuredClone(list) });
      if (url.match(/\/my\/projects\/7\/retrospectives\/6[12]/)) return json({ project_retrospective: structuredClone(retro) });
      return json({});
    }),
  );
  return calls;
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

const said = (text: string) => waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === text)).toBe(true));

describe("Rétrospectives", () => {
  afterEach(() => {
    cleanup();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  it("the list: newest first, kind, date, facilitator and counts, and the create link", async () => {
    stub();
    renderPage("/projets/7/retrospectives");
    const listH1 = await screen.findByRole("heading", { level: 1, name: "Rétrospectives" });
    await waitFor(() => expect(listH1).toHaveFocus());
    const items = within(screen.getByTestId("retro-list")).getAllByRole("listitem");
    expect(items[0]).toHaveTextContent("Rétro de fin de projetFin de projet10 décembre 2026 · Facilitation : Julie Exemple · 3 post-its · 1 tâche");
    expect(items[1]).toHaveTextContent("date à fixer · aucun post-it · aucune tâche");
    expect(within(items[0]!).getByRole("link", { name: "Rétro de fin de projet" })).toHaveAttribute("href", "/projets/7/retrospectives/61");
    expect(screen.getByRole("link", { name: "Nouvelle rétrospective" })).toHaveAttribute("href", "/projets/7/retrospectives/new");
  });

  it("an empty board says so and offers the first retro; a reader gets no create link", async () => {
    stub({ list: { ...LIST, retrospectives: [], project: { ...PROJECT, writable: false }, members: [] } });
    renderPage("/projets/7/retrospectives");
    expect(await screen.findByRole("heading", { level: 2, name: "Aucune rétrospective pour l'instant." })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Nouvelle rétrospective" })).not.toBeInTheDocument();
  });

  it("creates a retro through POST /recordings, then lands on it with the announcement", async () => {
    const calls = stub();
    renderPage("/projets/7/retrospectives/new");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Nouvelle rétrospective" });
    await waitFor(() => expect(h1).toHaveFocus());
    fireEvent.click(screen.getByRole("radio", { name: "Suivi" }));
    expect(screen.getByRole("textbox", { name: "Titre" })).toHaveAttribute("placeholder", "Rétro de suivi à 1 an");
    const fac = screen.getByRole("combobox", { name: "Facilitateur·rice" });
    fireEvent.focus(fac);
    fireEvent.change(fac, { target: { value: "tom" } });
    fireEvent.click(await screen.findByRole("option", { name: "Tom Dupont" }));
    fireEvent.click(screen.getByRole("button", { name: "Créer la rétrospective" }));

    await screen.findByRole("heading", { level: 1, name: "Rétro de fin de projet" });
    const post = calls.find((c) => c.url.endsWith("/recordings") && c.method === "POST")!;
    expect(post.hub).toBe("3");
    expect(post.body).toEqual({ type: "Retrospective", project_id: 7, parent_id: 50, title: "", kind: "follow_up", held_on: "2026-12-10", facilitator_id: 4 });
    await said("Rétrospective créée. La fiche projet est préremplie avec ce que My Semisto sait du projet.");
  });

  it("a refused creation is an alert that takes the focus", async () => {
    stub({ refusal: { status: 403, code: "read_only_project" } });
    renderPage("/projets/7/retrospectives/new");
    fireEvent.click(await screen.findByRole("button", { name: "Créer la rétrospective" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire");
    await waitFor(() => expect(alert).toHaveFocus());
  });

  it("a retro: its header, the steps strip, the pager, and the step heading takes the focus", async () => {
    stub();
    renderPage("/projets/7/retrospectives/61");
    const retroH1 = await screen.findByRole("heading", { level: 1, name: "Rétro de fin de projet" });
    await waitFor(() => expect(retroH1).toHaveFocus(), { timeout: 1000 });
    expect(screen.getByText(/Séance : 10 décembre 2026 · Facilitation : Julie Exemple/)).toBeInTheDocument();
    const strip = screen.getByRole("navigation", { name: "Étapes de la rétrospective" });
    expect(within(strip).getAllByRole("link").map((l) => l.textContent)).toEqual(["Préparation", "1. Timeline", "2. After Action Review", "3. KISS", "4. Décisions", "Suivi"]);
    expect(within(strip).getByRole("link", { name: "Préparation" })).toHaveAttribute("aria-current", "step");
    expect(screen.getByText("Étape 1 sur 6")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("link", { name: /Suivant · 1\. Timeline/ }));
    const h2 = await screen.findByRole("heading", { level: 2, name: "1. Timeline" });
    await waitFor(() => expect(h2).toHaveFocus());
    expect(within(strip).getByRole("link", { name: "1. Timeline" })).toHaveAttribute("aria-current", "step");
    expect(screen.getByText("Étape 2 sur 6")).toBeInTheDocument();

    fireEvent.click(within(strip).getByRole("link", { name: "4. Décisions" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "4. Décisions" })).toHaveFocus());
    expect(screen.queryByRole("link", { name: "Ouvrir la rétro dans l'ancienne version" })).not.toBeInTheDocument();
  });

  it("the preparation saves each field as it is written, through PATCH /recordings/:id", async () => {
    const calls = stub();
    renderPage("/projets/7/retrospectives/61?step=prep");
    await screen.findByRole("heading", { level: 2, name: "Préparation" });
    const hours = screen.getByRole("textbox", { name: "Heures de travail : Réel" });
    expect(hours).toHaveValue("42 h");
    fireEvent.change(hours, { target: { value: "44 h" } });
    fireEvent.blur(hours);
    await waitFor(() => expect(calls.some((c) => c.method === "PATCH")).toBe(true));
    const patch = calls.find((c) => c.method === "PATCH")!;
    expect(patch.url).toMatch(/\/recordings\/61$/);
    expect(patch.hub).toBe("3");
    expect(patch.body).toEqual({ project_sheet: { hours: { actual: "44 h" } } });
    await waitFor(() => expect(within(screen.getByTestId("retro-save-state")).getByRole("status")).toHaveTextContent(/^Enregistré$/));

    const rating = screen.getByRole("textbox", { name: "Note globale" });
    expect(rating).toHaveValue("4/5");
    fireEvent.change(rating, { target: { value: "5/5" } });
    await waitFor(() => expect(calls.some((c) => c.method === "PATCH" && (c.body as { client_rating?: string }).client_rating === "5/5")).toBe(true), {
      timeout: 2000,
    });
  });

  it("an empty title is refused on the field and never saved", async () => {
    const calls = stub();
    renderPage("/projets/7/retrospectives/61");
    const title = await screen.findByRole("textbox", { name: "Titre de la rétro" });
    fireEvent.change(title, { target: { value: "  " } });
    fireEvent.blur(title);
    expect(await screen.findByRole("alert")).toHaveTextContent("Une rétro garde un titre");
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(title).toHaveAttribute("aria-describedby", "retro-title-error");
    await act(() => new Promise((r) => setTimeout(r, 900)));
    expect(calls.some((c) => c.method === "PATCH")).toBe(false);

    // The same refusal, repeated, is a new alert (keyed by its number).
    const first = screen.getByRole("alert");
    fireEvent.blur(title);
    await waitFor(() => expect(screen.getByRole("alert")).not.toBe(first));
  });

  it("the agenda of the preparation moves to a step like the strip: the step heading takes the focus", async () => {
    stub();
    renderPage("/projets/7/retrospectives/61?step=prep");
    await screen.findByRole("heading", { level: 2, name: "Préparation" });
    const agenda = screen.getAllByRole("link", { name: "3. KISS" }).find((l) => !l.closest("[data-testid='retro-steps']"))!;
    fireEvent.click(agenda);
    await attendreFocus("heading", { level: 2, name: "3. KISS" });
  });

  it("a failed save says so without marking the field invalid", async () => {
    stub({ refusal: { status: 500, code: "server_error" } });
    renderPage("/projets/7/retrospectives/61");
    const liked = await screen.findByRole("textbox", { name: "Ce qu'il a apprécié" });
    fireEvent.change(liked, { target: { value: "La visite" } });
    fireEvent.blur(liked);
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("Ce champ n'a pas pu être enregistré. Ton texte est gardé");
    await waitFor(() => expect(alert).toHaveFocus());
    expect(liked).toHaveValue("La visite");
    expect(liked).not.toHaveAttribute("aria-invalid");
    expect(screen.getByTestId("retro-save-state")).toHaveTextContent("Non enregistré");
  });

  it("a reader reads the preparation without writing", async () => {
    stub({ retro: { ...RETRO, project: { ...PROJECT, writable: false }, members: [] } });
    renderPage("/projets/7/retrospectives/61");
    await screen.findByText("Tu lis ce projet sans pouvoir y écrire : la rétro se lit, sans se modifier.");
    expect(screen.getByRole("textbox", { name: "Note globale" })).toHaveAttribute("readonly");
    expect(screen.queryByRole("combobox", { name: "Facilitateur·rice" })).not.toBeInTheDocument();
    expect(screen.queryByTestId("retro-save-state")).not.toBeInTheDocument();
  });

  it("the v1 gestures are carried over: bookmark, copy the link, history, move, copy, archive, trash", async () => {
    const calls = stub();
    const router = renderPage("/projets/7/retrospectives/61?board=50");
    await screen.findByRole("heading", { level: 1, name: "Rétro de fin de projet" });
    fireEvent.click(await screen.findByRole("button", { name: "Mettre un signet" }));
    await waitFor(() => expect(calls.some((c) => c.method === "POST" && c.url.endsWith("/recordings/61/bookmark"))).toBe(true));
    expect(calls.find((c) => c.url.endsWith("/recordings/61/gestures"))?.hub).toBe("3");
    expect(screen.getByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Historique des modifications" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Déplacer vers un autre projet" })).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Archiver cette rétrospective" }));
    await waitFor(() => expect(calls.find((c) => c.method === "POST" && c.url.endsWith("/recordings/61/archive"))?.hub).toBe("3"));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/retrospectives"));
    await said("Rétrospective archivée.");
  });

  it("trashing the retro asks first, then DELETEs it and goes back to the list", async () => {
    const calls = stub();
    const router = renderPage("/projets/7/retrospectives/61?board=50");
    await screen.findByRole("heading", { level: 1, name: "Rétro de fin de projet" });
    fireEvent.click(screen.getByRole("button", { name: "Mettre cette rétrospective à la corbeille" }));
    const confirmation = await screen.findByRole("group", { name: "Mettre cette rétrospective à la corbeille ?" });
    expect(calls.some((c) => c.method === "DELETE")).toBe(false);
    fireEvent.click(within(confirmation).getByRole("button", { name: "Mettre cette rétrospective à la corbeille" }));
    await waitFor(() => expect(calls.some((c) => c.method === "DELETE" && c.url.endsWith("/recordings/61"))).toBe(true));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/retrospectives"));
    expect(router.state.location.search).toBe("?board=50");
  });

  it("a reader keeps the bookmark, the link and the history, and gets neither archive nor trash", async () => {
    stub({
      retro: { ...RETRO, project: { ...PROJECT, writable: false }, members: [] },
      gestes: { ...GESTES, writable: false, movable: false, copyable: false, notified: null },
    });
    renderPage("/projets/7/retrospectives/61");
    await screen.findByRole("heading", { level: 1, name: "Rétro de fin de projet" });
    expect(await screen.findByRole("button", { name: "Mettre un signet" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Copier le lien" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Archiver cette rétrospective" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Mettre cette rétrospective à la corbeille" })).not.toBeInTheDocument();
  });

  it("the #retro_note_<id> anchor of the v1 note page scrolls to the sticky note of its step", async () => {
    const defiler = vi.fn();
    window.HTMLElement.prototype.scrollIntoView = defiler;
    const note = { id: 77, kind: "keep", text: "Les visites sur place", author: "Julie Exemple", mine: false, votes_count: 0, voted: false };
    stub({ retro: { ...RETRO, retrospective: { ...RETRO.retrospective, notes: [note] } } });
    renderPage("/projets/7/retrospectives/61?board=50&step=kiss#retro_note_77");
    const post = await screen.findByText("Les visites sur place");
    await waitFor(() => expect(defiler).toHaveBeenCalled());
    expect(post.closest("li")).toHaveAttribute("id", "retro_note_77");
    expect(defiler.mock.instances.some((el) => (el as HTMLElement).id === "retro_note_77")).toBe(true);
  });
});
