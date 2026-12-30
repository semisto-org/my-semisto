import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingPage } from "../../api/meetings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { retainMeetingView } from "./view/MeetingView";

// These tests read the page's own running layout; the full-screen meeting
// view (« Vue réunion ») has its own tests in vue/.
beforeEach(() => [39, 40, 41].forEach((id) => retainMeetingView(id, false)));

// Le dépôt du transcript, « Cette réunion a eu lieu » et le compte rendu d'un
// événement ordinaire : ce que la fiche de réunion rend et envoie, par l'écran.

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


const FAILURE = {
  present: true, status: "failed", status_label: "échec", ready: false, audio_name: "reunion.mp3", duration_label: null,
  voices_total: 0, voices_attributed: 0, processing_since: null, unavailable: false, failure: "La transcription a échoué.",
  voices_url: "", download_url: null, can_retry: true, busy: false,
} as unknown as NonNullable<MeetingPage["transcript"]>;

type Call = { method: string; path: string; body: unknown };

function serve(base: MeetingPage, refuse: Record<string, [number, string] | [number, string, string]> = {}) {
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
      if (method !== "GET") {
        const body = init.body instanceof FormData ? { audio: (init.body.get("audio") as File).name } : init.body ? JSON.parse(String(init.body)) : undefined;
        calls.push({ method, path, body: body });
      }
      const refusal = refuse[`${method} ${path}`];
      if (refusal) return ok({ error: { code: refusal[1], reason: refusal[2] } }, refusal[0]);
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: structuredClone(base) });
      if (method === "POST") return ok({}, 201);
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

const said = () => screen.getByTestId("meeting-announce");
const ended: MeetingPage = { ...BASE, status: "ended" };

describe("Dépôt de l'enregistrement", () => {
  it("sends the recording, clears the form and says so (no crash on the reset)", async () => {
    const calls = serve({ ...ended, transcript: { present: false } });
    renderPage();
    const form = within(await screen.findByTestId("transcript-audio-form"));
    const field = form.getByLabelText("Déposer l'enregistrement") as HTMLInputElement;
    fireEvent.change(field, { target: { files: [new File(["x"], "reunion.mp3", { type: "audio/mpeg" })] } });
    fireEvent.click(form.getByRole("button", { name: "Déposer l'enregistrement" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toEqual({ method: "POST", path: "/recordings/40/transcript/audio", body: { audio: "reunion.mp3" } });
    await waitFor(() => expect(said()).toHaveTextContent("Enregistrement déposé : le serveur le transcrit."));
    expect(field.value).toBe("");
    expect(screen.queryByTestId("meeting-alert")).toBeNull();
  });

  it("asks for a file first, on the field", async () => {
    const calls = serve({ ...ended, transcript: { present: false } });
    renderPage();
    const form = within(await screen.findByTestId("transcript-audio-form"));
    fireEvent.click(form.getByRole("button", { name: "Déposer l'enregistrement" }));
    const field = form.getByLabelText("Déposer l'enregistrement");
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveFocus();
    expect(calls).toHaveLength(0);
  });

  it.each([
    [422, "audio_type_invalid", "Ce fichier n'est pas un enregistrement audio ou vidéo."],
    [422, "audio_too_large", "Cet enregistrement est trop lourd"],
    [409, "transcript_processing", "La transcription est en cours : attends qu'elle finisse avant de redéposer."],
  ] as const)("attaches the %s %s refusal to the file field", async (status, code, text) => {
    serve({ ...ended, transcript: { present: false } }, { "POST /recordings/40/transcript/audio": [status, code] });
    renderPage();
    const form = within(await screen.findByTestId("transcript-audio-form"));
    const field = form.getByLabelText("Déposer l'enregistrement");
    fireEvent.change(field, { target: { files: [new File(["x"], "notes.txt", { type: "text/plain" })] } });
    fireEvent.click(form.getByRole("button", { name: "Déposer l'enregistrement" }));
    const alert = await form.findByRole("alert");
    expect(alert).toHaveTextContent(text);
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field.getAttribute("aria-describedby")).toContain(alert.id);
    expect(field).toHaveFocus();
  });
});

describe("Dépôt d'un transcript déjà fait", () => {
  it("sends the pasted JSON and clears the form", async () => {
    const calls = serve({ ...ended, transcript: { present: false } });
    renderPage();
    const form = within(await screen.findByTestId("transcript-json-form"));
    const paste = form.getByLabelText("…ou colle le JSON ici") as HTMLTextAreaElement;
    fireEvent.change(paste, { target: { value: '[{"speaker":"A","text":"Bonjour"}]' } });
    fireEvent.click(form.getByRole("button", { name: "Déposer le transcript" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toEqual({ method: "POST", path: "/recordings/40/transcript", body: { transcript: '[{"speaker":"A","text":"Bonjour"}]' } });
    await waitFor(() => expect(said()).toHaveTextContent("Transcript déposé : les voix sont à attribuer."));
    expect(paste.value).toBe("");
  });

  it("sends the JSON file, read first", async () => {
    const calls = serve({ ...ended, transcript: { present: false } });
    renderPage();
    const form = within(await screen.findByTestId("transcript-json-form"));
    const file = new File(['[{"speaker":"A","text":"Salut"}]'], "export.json", { type: "application/json" });
    // jsdom ne sait pas lire un File : on lui donne sa lecture.
    Object.defineProperty(file, "text", { value: () => Promise.resolve('[{"speaker":"A","text":"Salut"}]') });
    fireEvent.change(form.getByLabelText("Déposer un transcript déjà fait"), { target: { files: [file] } });
    fireEvent.click(form.getByRole("button", { name: "Déposer le transcript" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]!.body).toEqual({ transcript: '[{"speaker":"A","text":"Salut"}]' });
  });

  it("attaches the refusal of a pasted JSON to the text area, and an empty form to the file field", async () => {
    serve({ ...ended, transcript: { present: false } }, { "POST /recordings/40/transcript": [422, "invalid_transcript"] });
    renderPage();
    const form = within(await screen.findByTestId("transcript-json-form"));
    fireEvent.click(form.getByRole("button", { name: "Déposer le transcript" }));
    const file = form.getByLabelText("Déposer un transcript déjà fait");
    await waitFor(() => expect(file).toHaveAttribute("aria-invalid", "true"));
    expect(file).toHaveFocus();

    const paste = form.getByLabelText("…ou colle le JSON ici");
    fireEvent.change(paste, { target: { value: "pas du json" } });
    expect(file).not.toHaveAttribute("aria-invalid");
    fireEvent.click(form.getByRole("button", { name: "Déposer le transcript" }));
    const alert = await form.findByRole("alert");
    expect(alert).toHaveTextContent("Ce n'est pas un transcript au format { speaker, text }.");
    expect(paste).toHaveAttribute("aria-invalid", "true");
    expect(paste.getAttribute("aria-describedby")).toBe(alert.id);
    expect(paste).toHaveFocus();
    expect(file).not.toHaveAttribute("aria-invalid");
  });
});

describe("Relancer la transcription, et le droit d'écrire", () => {
  it("starts it again and says so", async () => {
    const calls = serve({ ...ended, transcript: FAILURE });
    renderPage();
    fireEvent.click(await screen.findByTestId("transcript-retry"));
    await waitFor(() => expect(calls).toEqual([{ method: "POST", path: "/recordings/40/transcript/retry", body: undefined }]));
    await waitFor(() => expect(said()).toHaveTextContent("La transcription est relancée."));
  });

  it("shows a refusal of the retry in the page alert", async () => {
    serve({ ...ended, transcript: FAILURE }, { "POST /recordings/40/transcript/retry": [422, "no_audio"] });
    renderPage();
    fireEvent.click(await screen.findByTestId("transcript-retry"));
    expect(await screen.findByTestId("meeting-alert")).toHaveTextContent("Il n'y a pas d'enregistrement à retranscrire.");
  });

  it("offers neither the deposits nor the retry to a reader of the project, who still reads", async () => {
    serve({ ...ended, can_write: false, can_organize: false, transcript: { ...FAILURE, ready: true, voices_total: 2, voices_attributed: 1 } as NonNullable<MeetingPage["transcript"]> });
    renderPage();
    expect(await screen.findByTestId("meeting-transcript")).toHaveTextContent("Voix attribuées · 1/2");
    expect(screen.getByRole("link", { name: "Attribuer les voix" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Lire le transcript" })).toBeInTheDocument();
    expect(screen.queryByTestId("transcript-retry")).toBeNull();
    expect(screen.queryByTestId("meeting-transcript-depots")).toBeNull();
  });
});

describe("Cette réunion a eu lieu", () => {
  const PAST: MeetingPage = { ...BASE, status: "upcoming", can_record_past_meeting: true, held_defaults: { started_at: "2026-11-02T09:00", ended_at: "2026-11-02T11:00" } };

  it("is offered to organizers only, on a past meeting nobody started", async () => {
    serve({ ...PAST, can_record_past_meeting: false, held_defaults: null });
    renderPage();
    await screen.findByTestId("meeting-facts");
    expect(screen.queryByTestId("meeting-held")).toBeNull();
  });

  it("opens a form with the planned hours, says nobody is known, and records the meeting as held", async () => {
    const calls = serve(PAST);
    renderPage();
    fireEvent.click(await screen.findByTestId("meeting-held-open"));
    const form = within(await screen.findByTestId("meeting-held-form"));
    expect(form.getByRole("heading", { name: "Cette réunion a eu lieu ?" })).toHaveFocus();
    expect(form.getByLabelText("Début réel")).toHaveValue("2026-11-02T09:00");
    expect(form.getByLabelText("Fin réelle")).toHaveValue("2026-11-02T11:00");
    expect(screen.getByTestId("meeting-held-no-attendees")).toHaveTextContent("Les présents ne seront pas connus");
    fireEvent.change(form.getByLabelText("Fin réelle"), { target: { value: "2026-11-02T10:30" } });
    fireEvent.click(form.getByRole("button", { name: "Enregistrer comme tenue" }));
    await waitFor(() => expect(calls).toHaveLength(1));
    expect(calls[0]).toEqual({ method: "POST", path: "/recordings/40/meeting_held", body: { meeting_started_at: "2026-11-02T09:00", meeting_ended_at: "2026-11-02T10:30" } });
    await waitFor(() => expect(said()).toHaveTextContent("Réunion enregistrée comme tenue"));
  });

  it("asks for the start on its field, without calling the server", async () => {
    const calls = serve({ ...PAST, held_defaults: { started_at: null, ended_at: null } });
    renderPage();
    fireEvent.click(await screen.findByTestId("meeting-held-open"));
    const form = within(await screen.findByTestId("meeting-held-form"));
    fireEvent.click(form.getByRole("button", { name: "Enregistrer comme tenue" }));
    const start = form.getByLabelText("Début réel");
    expect(start).toHaveAttribute("aria-invalid", "true");
    expect(start).toHaveFocus();
    expect(calls).toHaveLength(0);
  });

  it("attaches the refusal of the hours to the end field, and says a changed state at the top", async () => {
    serve(PAST, { "POST /recordings/40/meeting_held": [422, "meeting_state", "la fin précède le début"] });
    renderPage();
    fireEvent.click(await screen.findByTestId("meeting-held-open"));
    const form = within(await screen.findByTestId("meeting-held-form"));
    fireEvent.click(form.getByRole("button", { name: "Enregistrer comme tenue" }));
    const end = form.getByLabelText("Fin réelle");
    await waitFor(() => expect(end).toHaveAttribute("aria-invalid", "true"));
    expect(end).toHaveFocus();
    expect(end.getAttribute("aria-describedby")).toBe(form.getByRole("alert").id);
    expect(form.getByLabelText("Début réel")).not.toHaveAttribute("aria-invalid");
    cleanup();
    serve(PAST, { "POST /recordings/40/meeting_held": [422, "meeting_state", "la réunion est déjà démarrée"] });
    renderPage();
    fireEvent.click(await screen.findByTestId("meeting-held-open"));
    const other = within(await screen.findByTestId("meeting-held-form"));
    fireEvent.click(other.getByRole("button", { name: "Enregistrer comme tenue" }));
    expect(await other.findByRole("alert")).toHaveTextContent("La réunion a changé d'état entre-temps");
  });
});

describe("Le compte rendu d'un événement ordinaire", () => {
  const EVENT: MeetingPage = {
    ...BASE,
    meeting_mode: false,
    status: null,
    minutes: { html: "<p>Ce qu'on a décidé</p>", by_nova: false, retouched: false, template: null, edited_by: null, edited_at: null, nova_stamp: null, edit_stamp: "Écrit par Léa Martin le 4 novembre à 17 h 32", public_link: { link: null } },
  } as unknown as MeetingPage;

  it("reads the minutes with their signature, and offers the public link to writers", async () => {
    const calls = serve(EVENT);
    renderPage();
    const section = within(await screen.findByTestId("event-minutes"));
    expect(section.getByText("Ce qu'on a décidé")).toBeInTheDocument();
    expect(section.getByText("Écrit par Léa Martin le 4 novembre à 17 h 32")).toBeInTheDocument();
    fireEvent.click(section.getByTestId("minutes-link-create"));
    await waitFor(() => expect(calls).toEqual([{ method: "POST", path: "/recordings/40/public_link", body: undefined }]));
  });

  it("shows an existing public link, and no link control without the right to write", async () => {
    serve({ ...EVENT, minutes: { ...EVENT.minutes!, public_link: { link: { active: true, path: "/p/abc" } } } });
    renderPage();
    expect(await screen.findByTestId("minutes-link-url")).toHaveValue(`${window.location.origin}/p/abc`);
    cleanup();
    serve({ ...EVENT, can_write: false, minutes: { ...EVENT.minutes!, public_link: null } });
    renderPage();
    expect(await screen.findByTestId("event-minutes")).toBeInTheDocument();
    expect(screen.queryByTestId("minutes-public-link")).toBeNull();
  });

  it("is read on an upcoming or running meeting, as in v1", async () => {
    for (const status of ["upcoming", "running"] as const) {
      serve({ ...EVENT, meeting_mode: true, status });
      renderPage();
      const section = within(await screen.findByTestId("event-minutes"));
      expect(section.getByText("Ce qu'on a décidé")).toBeInTheDocument();
      cleanup();
    }
  });

  it("is not shown twice on an ended meeting, whose minutes have their own section", async () => {
    serve({ ...EVENT, meeting_mode: true, status: "ended" });
    renderPage();
    await screen.findByTestId("meeting-facts");
    expect(screen.queryByTestId("event-minutes")).toBeNull();
  });
});
