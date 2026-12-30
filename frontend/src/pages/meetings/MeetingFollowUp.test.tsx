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
  event: { ics_url: "/schedule_entries/1/ical", google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false },
  id: 40,
  title: "Réunion d'équipe : novembre",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Coordination", url: "/app/projects/11" },
  training_location: null,
  when_label: null, location: null, video_url: null, meeting_link_offer: null,
  meet_presence: false, notes_html: null, cancelled: null,
  meeting_mode: true, can_organize: true, can_write: true, owner_options: [], people: [],
  status: "upcoming",
  type: null, previous: null, next: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin"], attendees: [],
  agenda: [], meeting_notes: [], my_note: null, actions: [], task_targets: null,
  minutes: null,
  minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

const LAST: NonNullable<MeetingPage["last_time"]> = {
  previous: { id: 39, label: "Réunion d'équipe : octobre · 3 novembre →", url: "/app/meetings/39" },
  summary_paragraphs: ["Le cursus est lancé.", "Reste ouvert le choix de l'installateur."],
  minutes: true,
  total: 3,
  tallies_title: "Les tâches de novembre 2026, par personne",
  tallies: [
    {
      owner_id: 2, owner: "Maximilienne-Clémentine Exemple-Vandenbroucke-de-la-Pépinière", total: 2, settled: 1, outstanding: 1, percent: 50, count_label: "1 faite sur 2", open_label: "1 ouverte",
      actions: [
        { id: 7, body: "Relire le budget", settled: true, state_label: "Réglée en séance" },
        { id: 8, body: "Écrire le protocole d'accueil", settled: false, state_label: "Encore ouverte" },
      ],
    },
    { owner_id: null, owner: null, total: 1, settled: 0, outstanding: 1, percent: 0, count_label: "aucune faite sur 1", open_label: "1 ouverte", actions: [] },
  ],
  open_tasks: [
    {
      id: 8, body: "Écrire le protocole d'accueil", kept: false, owner_id: 2, assignees: ["Maximilienne-Clémentine Exemple-Vandenbroucke-de-la-Pépinière"],
      since: { url: "/app/meetings/31", label: "Notée le 2 septembre 2026" }, age_label: "il y a 3 mois",
    },
    { id: 9, body: "Planifier la fête", kept: false, owner_id: null, assignees: [], since: { url: "/app/meetings/39", label: "Notée le 3 novembre 2026" }, age_label: "il y a un mois" },
  ],
  can_carry: true,
};

let transcriptKo = false;

function serve(base: MeetingPage, refuse: Record<string, [number, string]> = {}) {
  const state: MeetingPage = structuredClone(base);
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      if (method !== "GET") calls.push({ method, path, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const refusal = refuse[`${method} ${path}`];
      if (refusal) return ok({ error: { code: refusal[1] } }, refusal[0]);
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: structuredClone(state) });
      if (method === "GET" && path === "/recordings/40/transcript" && transcriptKo) return ok({ error: { code: "boom" } }, 500);
      if (method === "GET" && path === "/recordings/40/transcript")
        return ok({ transcript: { voices_total: 2, lines: [{ speaker: "A", speaker_name: "Léa Martin", text: "On commence." }, { speaker: "B", speaker_name: "Tom Exemple", text: "Le budget d'abord." }] } });
      const keep = (id: number) => state.last_time!.open_tasks.filter((a) => a.id === id).forEach((a) => (a.kept = true));
      const sort = path.match(/^\/recordings\/40\/last_time\/(carry|settle|abandon)\/(\d+)$/);
      if (sort) {
        const n = Number(sort[2]);
        if (sort[1] === "carry") keep(n);
        else state.last_time!.open_tasks = method === "POST" ? state.last_time!.open_tasks.filter((a) => a.id !== n) : structuredClone(base.last_time!.open_tasks);
        return ok({ meeting_action: {} }, 201);
      }
      if (method === "POST" && path === "/recordings/40/last_time/carry_all") {
        const left = state.last_time!.open_tasks.filter((a) => !a.kept);
        left.forEach((a) => keep(a.id));
        return ok({ meeting_actions: left.map(() => ({})) }, 201);
      }
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/meetings/40"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

function press(el: HTMLElement) {
  el.focus();
  fireEvent.click(el);
}

const said = () => screen.getByTestId("meeting-announce");

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Meeting page, the rest of v1", () => {
  it("reads who added it, its recurrence, when it ended and the useful links of its type", async () => {
    serve({
      ...BASE,
      status: "ended",
      creator: "Léa Martin",
      created_at: "2026-11-03T14:05:00+01:00",
      recurrence_label: "Toutes les semaines",
      ended_times: "Réunion terminée, de 09:30 à 11:05",
      type_links: [
        { id: 1, label: "Le tableau de bord", url: "/app/projects", internal: true },
        { id: 2, label: "Le dossier partagé", url: "https://drive.exemple.org/dossier", internal: false },
      ],
    });
    renderPage();
    const title = await screen.findByRole("heading", { level: 1 });
    const row = await screen.findByTestId("meeting-byline");
    expect(row).toHaveTextContent("Ajouté par Léa Martin");
    expect(row).toHaveTextContent("3 nov. 2026 à 14:05");
    expect(row.querySelector("time")).toHaveAttribute("dateTime", "2026-11-03T14:05:00+01:00");
    expect(row).toHaveTextContent("Récurrence : Toutes les semaines");
    expect(screen.getByText("Réunion terminée, de 09:30 à 11:05")).toBeInTheDocument();
    // Byline sits at the very bottom of the page, after the header title and useful links.
    const regionLinks = screen.getByRole("region", { name: "Liens utiles" });
    expect(title.compareDocumentPosition(row) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(regionLinks.compareDocumentPosition(row) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    const links = within(regionLinks);
    expect(links.getByRole("link", { name: "Le tableau de bord" })).not.toHaveAttribute("target");
    const external = links.getByRole("link", { name: "Le dossier partagé (s'ouvre dans un nouvel onglet)" });
    expect(external).toHaveAttribute("target", "_blank");
    expect(external).toHaveAttribute("rel", "noopener noreferrer");
  });

  it("« La dernière fois »: the summary, each person's tally and tasks, and carrying the open ones one by one", async () => {
    serve({ ...BASE, last_time: LAST });
    renderPage();
    const callout = within(await screen.findByRole("region", { name: "La dernière fois" }));
    expect(callout.getByRole("button", { name: "La dernière fois" })).toHaveAttribute("aria-expanded", "true");
    expect(callout.getByText("Le cursus est lancé.")).toBeInTheDocument();
    expect(callout.getByRole("link", { name: "Réunion d'équipe : octobre · 3 novembre →" })).toHaveAttribute("href", "/meetings/39");
    expect(callout.getByRole("link", { name: "Voir le compte rendu" })).toHaveAttribute("href", "/meetings/39");

    const tom = callout.getByRole("button", { name: "Les tâches de Maximilienne-Clémentine Exemple-Vandenbroucke-de-la-Pépinière, 1 faite sur 2, 1 ouverte" });
    expect(tom).toHaveAttribute("aria-expanded", "false");
    press(tom);
    expect(tom).toHaveAttribute("aria-expanded", "true");
    expect(callout.getByText("Réglée en séance")).toBeVisible();
    expect(callout.getByText("Sans porteur", { selector: "span" })).toBeInTheDocument();
  });

  it("sorts every task still open: done and dropped can be undone, kept and handed over join the meeting", async () => {
    const calls = serve({ ...BASE, people: [{ id: 5, name: "Tom Exemple" }], last_time: LAST });
    renderPage();
    const sort = within(await screen.findByRole("region", { name: /Tâches encore ouvertes/ }));
    expect(sort.getByRole("heading", { level: 2 })).toHaveTextContent("2 à trier");
    expect(sort.getByRole("link", { name: "Notée le 2 septembre 2026" })).toHaveAttribute("href", "/meetings/31");
    expect(sort.getByRole("heading", { level: 3, name: "Sans porteur" })).toBeInTheDocument();

    press(sort.getByRole("button", { name: "Abandonner « Planifier la fête »" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Planifier la fête » est abandonnée"));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/last_time/abandon/9" });
    press(await sort.findByRole("button", { name: "Annuler « Planifier la fête »" }));
    await waitFor(() => expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/40/last_time/abandon/9" }));
    press(await sort.findByRole("button", { name: "Faite « Planifier la fête »" }));
    await sort.findByText("Faite", { selector: "span" });
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/last_time/settle/9" });

    press(sort.getByRole("button", { name: "Confier « Écrire le protocole d'accueil »" }));
    fireEvent.click(sort.getByRole("combobox"));
    fireEvent.click(await sort.findByRole("option", { name: "Tom Exemple" }));
    await sort.findByText("Confiée à Tom Exemple");
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/last_time/carry/8", body: { assignee_id: 5 } });
    expect(sort.getByText("Tout est trié, vous pouvez commencer.")).toBeInTheDocument();
  });

  it("« Tout garder » keeps every open task and puts the focus on the title", async () => {
    const calls = serve({ ...BASE, last_time: LAST });
    renderPage();
    press(await screen.findByRole("button", { name: "Tout garder" }));
    await waitFor(() => expect(said()).toHaveTextContent("2 tâches rejoignent celles de cette réunion."));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/last_time/carry_all" });
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Tâches encore ouvertes"));
    expect(screen.getAllByText("Gardée")).toHaveLength(2);
  });

  it("a refusal is an alert that takes the focus; a reader gets no gesture; six tasks at first", async () => {
    serve({ ...BASE, last_time: LAST }, { "POST /recordings/40/last_time/carry/9": [409, "already_settled"] });
    renderPage();
    press(await screen.findByRole("button", { name: "Garder « Planifier la fête »" }));
    const alert = await screen.findByTestId("meeting-alert");
    expect(alert).toHaveTextContent("Cette tâche a été soldée entre-temps : la page vient d'être relue.");
    expect(document.activeElement).toBe(alert);
    cleanup();

    const many = Array.from({ length: 9 }, (_, i) => ({ ...LAST.open_tasks[1]!, id: 100 + i, body: `Tâche ${i}` }));
    serve({ ...BASE, can_write: false, last_time: { ...LAST, can_carry: false, open_tasks: many } });
    renderPage();
    expect(await screen.findAllByTestId("triage-row")).toHaveLength(6);
    expect(screen.queryByRole("button", { name: /Garder/ })).not.toBeInTheDocument();
    press(screen.getByRole("button", { name: "Voir les 3 autres tâches" }));
    expect(screen.getAllByTestId("triage-row")).toHaveLength(9);
  });

  it("folded once the meeting has ended, it opens on demand", async () => {
    serve({ ...BASE, status: "ended", last_time: LAST });
    renderPage();
    const button = await screen.findByRole("button", { name: "La dernière fois" });
    expect(button).toHaveAttribute("aria-expanded", "false");
    expect(screen.queryByText("Le cursus est lancé.")).not.toBeInTheDocument();
    press(button);
    expect(await screen.findByText("Le cursus est lancé.")).toBeVisible();
  });

  it("the transcript reads its state and its lines, which take the focus once opened", async () => {
    serve({
      ...BASE,
      status: "ended",
      transcript: {
        present: true, status: "ready", status_label: "transcrit sur le serveur · 12 min", ready: true, audio_name: "reunion.m4a", duration_label: "1 h 32",
        voices_total: 2, voices_attributed: 1, processing_since: null, unavailable: false, failure: null,
        voices_url: "/app/meetings/40/voices", download_url: "/api/v1/recordings/40/transcript/download",
      },
    });
    renderPage();
    const section = within(await screen.findByRole("region", { name: "Enregistrement et transcript" }));
    expect(section.getByTestId("meeting-transcript-chips")).toHaveTextContent("État : transcrit sur le serveur · 12 min");
    expect(section.getByText("Voix attribuées · 1/2")).toBeInTheDocument();
    expect(section.getByRole("link", { name: "Télécharger le fichier" })).toHaveAttribute("href", "/api/v1/recordings/40/transcript/download");
    expect(section.getByRole("link", { name: "Attribuer les voix" })).toHaveAttribute("href", "/meetings/40/voices");
    const read = section.getByRole("button", { name: "Lire le transcript" });
    press(read);
    const title = await section.findByRole("heading", { name: "Le transcript · 2 répliques · 2 voix" });
    await waitFor(() => expect(document.activeElement).toBe(title));
    expect(section.getByText("Le budget d'abord.")).toBeInTheDocument();
    expect(read).toHaveAttribute("aria-expanded", "true");

    // A later reread that fails keeps the lines already read.
    transcriptKo = true;
    press(section.getByRole("button", { name: "Refermer le transcript" }));
    press(section.getByRole("button", { name: "Lire le transcript" }));
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Le transcript · 2 répliques"));
    await new Promise((r) => setTimeout(r, 100));
    expect(section.getByText("Le budget d'abord.")).toBeInTheDocument();
    expect(section.queryByRole("alert")).not.toBeInTheDocument();
    transcriptKo = false;
  });

  it("an ended meeting without a transcript says so; a failure says what went wrong", async () => {
    serve({ ...BASE, status: "ended", transcript: { present: false } });
    renderPage();
    expect(await screen.findByText("Rien de déposé pour l'instant.")).toBeInTheDocument();
    cleanup();

    serve({
      ...BASE,
      status: "ended",
      transcript: {
        present: true, status: "failed", status_label: "la transcription a échoué", ready: false, audio_name: null, duration_label: null,
        voices_total: 0, voices_attributed: 0, processing_since: null, unavailable: false, failure: "Le serveur n'a pas réussi à lire ce fichier audio.",
        voices_url: "/app/meetings/40/voices", download_url: null,
      },
    });
    renderPage();
    expect(await screen.findByText("Le serveur n'a pas réussi à lire ce fichier audio.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Lire le transcript" })).not.toBeInTheDocument();
  });
});
