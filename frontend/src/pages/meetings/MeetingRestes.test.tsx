import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AgendaPoint, MeetingAction, MeetingPage } from "../../api/meetings";
import { repondreSommaireVide } from "../../test/sommaireVide";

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
  project: { id: 11, name: "Coordination", url: "/app/projets/11" },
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
  creator: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], comments_closed: false, can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

function serve(page: Partial<MeetingPage> = {}, refuse: Record<string, [number, string]> = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      const body = init.body instanceof FormData ? init.body : init.body ? JSON.parse(String(init.body)) : undefined;
      if (method !== "GET") calls.push({ method, path, body });
      const refus = refuse[`${method} ${path}`];
      if (refus) return ok({ error: { code: refus[1] } }, refus[0]);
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
    const verger = await screen.findByRole("button", { name: /Modifier la note du point.*Verger/ });
    expect(screen.queryByRole("button", { name: /note du point.*Pause/ })).not.toBeInTheDocument();
    press(verger);
    const editeur = await screen.findByRole("textbox", { name: "Note du point « Verger »" });
    await waitFor(() => expect(document.activeElement).toBe(editeur));
    editeur.innerHTML = "<p>On plante en mars.</p>";
    fireEvent.input(editeur);
    press(screen.getByRole("button", { name: "Enregistrer la note" }));
    await waitFor(() => expect(said()).toHaveTextContent("La note de « Verger » est enregistrée."));
    expect(calls.at(-1)).toEqual({ method: "PUT", path: "/recordings/40/agenda_items/2/note", body: { body_html: "<p>On plante en mars.</p>" } });
    await waitFor(() => expect(screen.queryByTestId("point-note-editor")).not.toBeInTheDocument());
  });
});

describe("The detail of a task", () => {
  it("writes the description and adds then ticks a subtask", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: /Description et sous-tâches/ }));
    const detail = within(await screen.findByTestId("task-detail"));
    const editeur = detail.getByRole("textbox", { name: "Description de la tâche" });
    expect(editeur).toHaveTextContent("Appeler lundi");
    editeur.innerHTML = "<p>Appeler lundi matin</p>";
    fireEvent.input(editeur);
    press(detail.getByRole("button", { name: "Enregistrer la description" }));
    await waitFor(() => expect(said()).toHaveTextContent("La description de « Relancer la commune » est enregistrée."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/meeting_actions/7/description", body: { description: "<p>Appeler lundi matin</p>" } });

    // An empty title is an alert on the field.
    press(detail.getByRole("button", { name: "Ajouter la sous-tâche" }));
    const champ = detail.getByRole("textbox", { name: "Nouvelle sous-tâche" });
    expect(await detail.findByRole("alert")).toHaveTextContent("Écris le titre de la sous-tâche.");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(champ);

    fireEvent.change(champ, { target: { value: "Prévenir Tom" } });
    press(detail.getByRole("button", { name: "Ajouter la sous-tâche" }));
    await waitFor(() => expect(said()).toHaveTextContent("Sous-tâche « Prévenir Tom » ajoutée."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/meeting_actions/7/subtasks", body: { title: "Prévenir Tom" } });

    fireEvent.click(detail.getByRole("checkbox", { name: "Trouver le numéro" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Trouver le numéro » est faite."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/meeting_actions/7/subtasks/31", body: {} });

    fireEvent.keyDown(editeur, { key: "Escape" });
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
    const calls = serve({ status: "ended" });
    renderPage();
    const zone = within(await screen.findByTestId("meeting-note-import"));
    fireEvent.click(zone.getByRole("radio", { name: "Remplacer mes notes" }));
    const fichier = new File(["x"], "notes.docx", { type: "application/vnd.openxmlformats-officedocument.wordprocessingml.document" });
    fireEvent.change(zone.getByTestId("meeting-note-import-file"), { target: { files: [fichier] } });
    await waitFor(() => expect(said()).toHaveTextContent("Le document Word remplace tes notes."));
    const envoi = calls.find((c) => c.path === "/recordings/40/meeting_notes/import")!;
    const form = envoi.body as FormData;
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
    expect(await screen.findByTestId("meeting-note-error")).toHaveTextContent("Ce fichier n'est pas un document Word (.docx).");
  });
});

describe("Planifier la prochaine", () => {
  it("is a link to the composer, filled from this edition, on an ended meeting", async () => {
    serve({ status: "ended", next_edition: { hub_id: 1, project_id: 11 } });
    renderPage();
    expect(await screen.findByRole("link", { name: "Planifier la prochaine" })).toHaveAttribute("href", "/events/new?hub=1&target_project_id=11&next_from=40");
  });

  it("is not offered while the meeting is not over", async () => {
    serve();
    renderPage();
    await screen.findByRole("heading", { level: 1 });
    expect(screen.queryByRole("link", { name: "Planifier la prochaine" })).not.toBeInTheDocument();
  });
});
