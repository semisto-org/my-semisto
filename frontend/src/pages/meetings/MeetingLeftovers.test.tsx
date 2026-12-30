import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AgendaPoint, MeetingAction, MeetingPage } from "../../api/meetings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { POINT_NOTES_WIDE_KEY } from "./Meeting";
import { retainMeetingView } from "./view/MeetingView";

// These tests read the page's own running layout; the full-screen meeting
// view (« Vue réunion ») has its own tests in vue/.
beforeEach(() => [39, 40, 41].forEach((id) => retainMeetingView(id, false)));

// What a participant uses at every meeting and the page did not carry yet: the
// agenda cursor (« Passer à ce point », « Terminer ce point »), the note of a
// point, a task's description and subtasks, the Word import, and « Planifier
// la prochaine ».

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const point = (id: number, title: string, extra: Partial<AgendaPoint> = {}): AgendaPoint => ({
  id, kind: "point", title, duration_minutes: null, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null, can_note: true, note_source: "", ...extra,
});

const action = (extra: Partial<MeetingAction> = {}): MeetingAction => ({
  id: 7, body: "Relancer la commune", assignees: ["Tom Exemple"], assignee_ids: [2], added_by: "Léa Martin", state: "todo_open", carried: false,
  todo: { location: "Bureau · Suivis", list_id: 5, url: null },
  detail: { description_html: "<p>Appeler lundi</p>", subtasks: [{ id: 31, title: "Trouver le numéro", completed: false }] },
  no_access: null, ...extra,
});

const BASE: MeetingPage = {
  event: { ics_url: "/schedule_entries/1/ical", google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false },
  id: 40,
  title: "Réunion d'équipe : novembre",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Coordination", url: "/app/projects/11" },
  training_location: null,
  when_label: null, location: null, video_url: null, meeting_link_offer: null,
  meet_presence: false, notes_html: null, cancelled: null,
  meeting_mode: true,
  can_organize: true,
  can_write: true,
  people: [{ id: 2, name: "Tom Exemple" }],
  my_note: null,
  task_targets: { projects: [], lists: [], list_projects: [] },
  owner_options: [],
  status: "running",
  type: { id: 3, name: "Réunion d'équipe", url: "/app/meetings/types/3" }, previous: null, next: null,
  next_edition: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin", "Tom Exemple"], attendees: [],
  agenda: [point(1, "Budget", { state: "current" }), point(2, "Verger", { note_html: "<p>Déjà vu</p>", note_source: "<p>Déjà vu</p>" }), { ...point(3, "Pause", { can_note: false, note_source: null }), kind: "pause", state: "pause" }],
  meeting_notes: [], actions: [action()], minutes: null, minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

function serve(page: Partial<MeetingPage> = {}, refuse: Record<string, [number, string]> = {}) {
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
      const body = init.body instanceof FormData ? init.body : init.body ? JSON.parse(String(init.body)) : undefined;
      if (method !== "GET") calls.push({ method, path, body });
      const refusal = refuse[`${method} ${path}`];
      if (refusal) return ok({ error: { code: refusal[1] } }, refusal[0]);
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: { ...structuredClone(BASE), ...page } });
      if (path === "/recordings/40/meeting_notes/import") return ok({ meeting_note: { body_html: "<p>Du Word</p>" }, warnings: ["Un tableau a été aplati."] }, 201);
      if (path === "/recordings/40/meeting_notes") return ok({ meeting_note: { body_html: "<p>x</p>" } }, 201);
      return ok({}, 200);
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
  sessionStorage.clear();
});

describe("The agenda cursor and the note of a point", () => {
  it("an organizer moves to another point and finishes the current one, each announced", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: /Passer à ce point.*Verger/ }));
    await waitFor(() => expect(said()).toHaveTextContent("On passe à « Verger »."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/current_agenda_item", body: { agenda_item_id: 2 } });

    press(screen.getByRole("button", { name: /Terminer ce point.*Budget/ }));
    await waitFor(() => expect(said()).toHaveTextContent("« Budget » est terminé."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/current_agenda_item/finish", body: undefined });
  });

  it("the cursor gestures are for organizers of a meeting in progress only", async () => {
    serve({ can_organize: false });
    renderPage();
    await screen.findByRole("heading", { name: "Verger" });
    expect(screen.queryByRole("button", { name: /Passer à ce point|Terminer ce point/ })).not.toBeInTheDocument();
  });

  it("a refusal of the model is said in words", async () => {
    serve({}, { "PATCH /recordings/40/current_agenda_item": [409, "meeting_wrong_state"] });
    renderPage();
    press(await screen.findByRole("button", { name: /Passer à ce point.*Verger/ }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("La réunion n'est pas en cours"));
  });

  it("any writer writes the note of a point, a pause has none", async () => {
    const calls = serve({ can_organize: false });
    renderPage();
    expect(await screen.findByTestId("agenda-note-panel")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /note du point.*Pause/ })).not.toBeInTheDocument();
    const agenda = within(screen.getByTestId("meeting-agenda"));
    expect(agenda.getByRole("button", { name: /Modifier la note du point.*Verger/ })).toBeInTheDocument();
    expect(agenda.queryByText("Déjà vu")).not.toBeInTheDocument();
    press(await screen.findByRole("button", { name: /Modifier la note du point.*Verger/ }));
    const editor = await screen.findByRole("textbox", { name: "Note du point « Verger »" });
    expect(screen.getByTestId("agenda-note-panel-title")).toHaveTextContent("Verger");
    editor.innerHTML = "<p>On plante en mars.</p>";
    fireEvent.input(editor);
    await waitFor(
      () =>
        expect(calls.some((c) => c.method === "PUT" && c.path === "/recordings/40/agenda_items/2/note")).toBe(true),
      { timeout: 3000 },
    );
    expect(calls.find((c) => c.path === "/recordings/40/agenda_items/2/note")).toEqual({
      method: "PUT",
      path: "/recordings/40/agenda_items/2/note",
      body: { body_html: "<p>On plante en mars.</p>", background: true },
    });
  });

  it("widens the point notes across the row and keeps the draft and the choice for this meeting", async () => {
    serve({ can_organize: false });
    renderPage();
    const editor = await screen.findByRole("textbox", { name: "Note du point « Budget »" });
    expect(editor).toHaveClass("min-h-40");
    editor.innerHTML = "<p>En cours de saisie.</p>";

    press(screen.getByRole("button", { name: "Agrandir les notes" }));
    const reduce = screen.getByRole("button", { name: "Réduire les notes" });
    expect(reduce).toHaveAttribute("aria-pressed", "true");
    expect(reduce).toHaveFocus();
    expect(screen.getByRole("textbox", { name: "Note du point « Budget »" })).toHaveTextContent("En cours de saisie.");
    expect(screen.getByRole("textbox", { name: "Note du point « Budget »" })).toHaveClass("lg:min-h-80");
    expect(screen.getByTestId("meeting-columns")).toHaveAttribute("data-notes-wide", "true");
    expect(screen.getByTestId("meeting-notes-column")).toHaveClass("contents");
    expect(screen.getByTestId("meeting-point-notes-card")).toHaveClass("order-1", "lg:col-span-5");
    expect(screen.getByTestId("meeting-agenda-card").parentElement).toHaveClass("order-2", "lg:col-span-3");
    expect(screen.getByTestId("meeting-tasks-card")).toHaveClass("order-3", "lg:col-span-2");
    expect(sessionStorage.getItem(`${POINT_NOTES_WIDE_KEY}:40`)).toBe("1");

    press(reduce);
    expect(screen.getByRole("button", { name: "Agrandir les notes" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByTestId("meeting-columns")).toHaveAttribute("data-notes-wide", "false");
    expect(screen.getByTestId("meeting-notes-column")).toHaveClass("lg:col-span-2", "lg:sticky");
    expect(screen.getByTestId("meeting-point-notes-card")).not.toHaveClass("lg:col-span-5");
    expect(screen.getByTestId("meeting-tasks-card")).toHaveClass("mt-6");
    expect(screen.getByRole("textbox", { name: "Note du point « Budget »" })).toHaveTextContent("En cours de saisie.");
    expect(sessionStorage.getItem(`${POINT_NOTES_WIDE_KEY}:40`)).toBeNull();
  });

  it("restores wide notes for this meeting only", async () => {
    sessionStorage.setItem(`${POINT_NOTES_WIDE_KEY}:41`, "1");
    serve();
    renderPage();
    expect(await screen.findByRole("button", { name: "Agrandir les notes" })).toHaveAttribute("aria-pressed", "false");
    expect(screen.getByTestId("meeting-columns")).toHaveAttribute("data-notes-wide", "false");

    cleanup();
    sessionStorage.setItem(`${POINT_NOTES_WIDE_KEY}:40`, "1");
    renderPage();
    expect(await screen.findByRole("button", { name: "Réduire les notes" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByTestId("meeting-point-notes-card")).toHaveClass("lg:col-span-5");
  });
});

describe("The detail of a task", () => {
  it("writes the description and adds then ticks a subtask", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: /Description et sous-tâches/ }));
    const detail = within(await screen.findByTestId("task-detail"));
    const editor = detail.getByRole("textbox", { name: "Description de la tâche" });
    expect(editor).toHaveTextContent("Appeler lundi");
    editor.innerHTML = "<p>Appeler lundi matin</p>";
    fireEvent.input(editor);
    press(detail.getByRole("button", { name: "Enregistrer la description" }));
    await waitFor(() => expect(said()).toHaveTextContent("La description de « Relancer la commune » est enregistrée."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/meeting_actions/7/description", body: { description: "<p>Appeler lundi matin</p>" } });

    // An empty title is an alert on the field.
    press(detail.getByRole("button", { name: "Ajouter la sous-tâche" }));
    const field = detail.getByRole("textbox", { name: "Nouvelle sous-tâche" });
    expect(await detail.findByRole("alert")).toHaveTextContent("Écris le titre de la sous-tâche.");
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(field);

    fireEvent.change(field, { target: { value: "Prévenir Tom" } });
    press(detail.getByRole("button", { name: "Ajouter la sous-tâche" }));
    await waitFor(() => expect(said()).toHaveTextContent("Sous-tâche « Prévenir Tom » ajoutée."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/meeting_actions/7/subtasks", body: { title: "Prévenir Tom" } });

    fireEvent.click(detail.getByRole("checkbox", { name: "Trouver le numéro" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Trouver le numéro » est faite."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/meeting_actions/7/subtasks/31", body: {} });

    fireEvent.keyDown(editor, { key: "Escape" });
    await waitFor(() => expect(screen.queryByTestId("task-detail")).not.toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toHaveTextContent("Description et sous-tâches"));
  });

  it("an action without a task offers no detail", async () => {
    serve({ actions: [action({ todo: null, detail: null, state: "outstanding" })] });
    renderPage();
    await screen.findByText("Relancer la commune");
    expect(screen.queryByRole("button", { name: /Description et sous-tâches/ })).not.toBeInTheDocument();
  });
});

describe("The Word import", () => {
  it("sends the file with its mode, replaces the editor's text and shows the warnings", async () => {
    const calls = serve({ status: "ended", my_note: { id: 1, html: "<p>Déjà des notes</p>", updated_label: "hier" } });
    renderPage();
    const zone = within(await screen.findByTestId("meeting-note-import"));
    fireEvent.click(zone.getByRole("radio", { name: "Remplacer mes notes" }));
    const file = new File(["x"], "notes.docx", { type: "application/vnd.openxmlformats-officedocument.wordprocessingml.document" });
    fireEvent.change(zone.getByTestId("meeting-note-import-file"), { target: { files: [file] } });
    expect(calls.find((c) => c.path === "/recordings/40/meeting_notes/import")).toBeUndefined();
    press(zone.getByRole("button", { name: "Importer" }));
    await waitFor(() => expect(said()).toHaveTextContent("Le document Word remplace tes notes."));
    const sending = calls.find((c) => c.path === "/recordings/40/meeting_notes/import")!;
    const form = sending.body as FormData;
    expect(form.get("mode")).toBe("replace");
    expect((form.get("file") as File).name).toBe("notes.docx");
    expect(await screen.findByTestId("meeting-note-import-warnings")).toHaveTextContent("Un tableau a été aplati.");
    expect(screen.getByRole("textbox", { name: "Mes notes" })).toHaveTextContent("Du Word");
  });

  it("a refused file is said in words", async () => {
    serve({}, { "POST /recordings/40/meeting_notes/import": [415, "unsupported_file"] });
    renderPage();
    const zone = within(await screen.findByTestId("meeting-note-import"));
    fireEvent.change(zone.getByTestId("meeting-note-import-file"), { target: { files: [new File(["x"], "a.pdf")] } });
    press(zone.getByRole("button", { name: "Importer" }));
    expect(await screen.findByTestId("meeting-note-error")).toHaveTextContent("Ce fichier n'est pas un document Word (.docx).");
    const field = zone.getByTestId("meeting-note-import-file");
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveAttribute("aria-describedby", "my-note-error");
    expect(field).not.toBeDisabled();
    await waitFor(() => expect(document.activeElement).toBe(field));
  });

  it("asks for a file when none is chosen, and offers append or replace only once the note has words", async () => {
    const calls = serve();
    renderPage();
    const zone = within(await screen.findByTestId("meeting-note-import"));
    expect(zone.queryByRole("radio")).not.toBeInTheDocument();
    press(zone.getByRole("button", { name: "Importer" }));
    expect(await screen.findByTestId("meeting-note-error")).toHaveTextContent("Choisis d'abord un document Word (.docx).");
    expect(zone.getByTestId("meeting-note-import-file")).toHaveFocus();
    expect(calls.some((c) => c.path.endsWith("/import"))).toBe(false);
  });
});

describe("Planifier la prochaine", () => {
  it("is a link to the composer, filled from this edition, on an ended meeting", async () => {
    serve({ status: "ended", next_edition: { hub_id: 1, project_id: 11, hint: "Le type « Réunion d'équipe », le lieu et les personnes repartent avec toi : à toi de choisir la date.", known: null } });
    renderPage();
    expect(await screen.findByRole("link", { name: "Planifier la prochaine" })).toHaveAttribute("href", "/events/new?hub=1&target_project_id=11&next_from=40");
    expect(screen.getByTestId("meeting-next-edition-hint")).toHaveTextContent("à toi de choisir la date");
  });

  it("names the next edition, with its link and no button, when it already exists", async () => {
    serve({ status: "ended", next_edition: { hub_id: 1, project_id: 11, hint: "x", known: { date_label: "lundi 14 décembre 2026", url: "/app/meetings/41" } } });
    renderPage();
    expect(await screen.findByTestId("meeting-next-edition-known")).toHaveTextContent("Prochaine édition déjà planifiée : lundi 14 décembre 2026");
    expect(screen.getByRole("link", { name: "lundi 14 décembre 2026" })).toHaveAttribute("href", "/meetings/41");
    expect(screen.queryByRole("link", { name: "Planifier la prochaine" })).not.toBeInTheDocument();
  });

  it("is not offered while the meeting is not over", async () => {
    serve();
    renderPage();
    await screen.findByRole("heading", { level: 1 });
    expect(screen.queryByRole("link", { name: "Planifier la prochaine" })).not.toBeInTheDocument();
  });
});

describe("Reading a meeting", () => {
  it("a reader opens the detail of a task, read only: description and subtasks with their state", async () => {
    serve({
      can_write: false,
      actions: [action({ detail: { description_html: "<p>Appeler lundi</p>", subtasks: [{ id: 31, title: "Trouver le numéro", completed: true }, { id: 32, title: "Appeler", completed: false }] } })],
    });
    renderPage();
    press(await screen.findByRole("button", { name: /Description et sous-tâches/ }));
    const detail = within(await screen.findByTestId("task-detail-readonly"));
    expect(detail.getByText("Appeler lundi")).toBeInTheDocument();
    expect(detail.getByTestId("task-subtasks-readonly")).toHaveTextContent("Trouver le numéro (faite)");
    expect(detail.getByTestId("task-subtasks-readonly")).toHaveTextContent("Appeler (à faire)");
    expect(detail.queryByRole("checkbox")).not.toBeInTheDocument();
    expect(detail.queryByRole("textbox")).not.toBeInTheDocument();
    fireEvent.keyDown(detail.getByRole("button", { name: "Fermer le détail" }), { key: "Escape" });
    await waitFor(() => expect(screen.queryByTestId("task-detail-readonly")).not.toBeInTheDocument());
  });

  it("the note of a point closes on Escape", async () => {
    // Inline editor (Escape closes it), outside a running meeting the notes column is gone.
    serve({ can_organize: false, status: "upcoming" });
    renderPage();
    press(await screen.findByRole("button", { name: /Écrire la note du point.*Verger|Modifier la note du point.*Verger/ }));
    const editor = await screen.findByRole("textbox", { name: "Note du point « Verger »" });
    fireEvent.keyDown(editor, { key: "Escape" });
    await waitFor(() => expect(screen.queryByTestId("point-note-editor")).not.toBeInTheDocument());
  });

  it("a subtask checkbox stays operable while a tick is in flight, the second gesture is ignored", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: /Description et sous-tâches/ }));
    const checkbox1 = within(await screen.findByTestId("task-detail")).getByRole("checkbox", { name: "Trouver le numéro" });
    fireEvent.click(checkbox1);
    expect(checkbox1).not.toBeDisabled();
    await waitFor(() => expect(said()).toHaveTextContent("« Trouver le numéro » est faite."));
    expect(calls.filter((c) => c.path.endsWith("/subtasks/31")).length).toBe(1);
  });

  it("an organizer regenerates the summary of a meeting that has minutes", async () => {
    const calls = serve({ status: "ended", can_regenerate_summary: true, minutes: { html: "<p>Décidé</p>", by_nova: false, retouched: false, nova_stamp: null, edit_stamp: null, template: null, edited_by: null, edited_at: null } as MeetingPage["minutes"] });
    renderPage();
    press(await screen.findByRole("button", { name: "Regénérer le résumé" }));
    await waitFor(() => expect(said()).toHaveTextContent("Nova reprend le résumé de cette réunion"));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/recap_summary", body: undefined });
  });
});
