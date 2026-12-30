import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AgendaPoint, MeetingPage } from "../../api/meetings";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { retainMeetingView } from "./view/MeetingView";

// These tests read the page's own running layout; the full-screen meeting
// view (« Vue réunion ») has its own tests in vue/.
beforeEach(() => [39, 40, 41].forEach((id) => retainMeetingView(id, false)));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const point = (id: number, title: string, extra: Partial<AgendaPoint> = {}): AgendaPoint => ({
  id, kind: "point", title, duration_minutes: null, owner: null, owner_id: null, state: "pending", description_html: null, note_html: null, ...extra,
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
  people: [],
  my_note: null,
  task_targets: null,
  owner_options: [{ id: 1, name: "Léa Martin" }, { id: 2, name: "Tom Exemple" }],
  status: "upcoming",
  type: null, previous: null, next: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin", "Tom Exemple"], attendees: [],
  agenda: [point(1, "Budget"), point(2, "Verger"), { ...point(3, "Pause"), kind: "pause", state: "pause" }],
  meeting_notes: [], actions: [], minutes: null, minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

// A small server holding one meeting: the page reads its state, each gesture
// changes it. `refuse` answers a given "METHOD path" with an error code.
function serve(refuse: Record<string, [number, string]> = {}, start: Partial<MeetingPage> = {}) {
  const state: MeetingPage = { ...structuredClone(BASE), ...start };
  const calls: Call[] = [];
  let next = 10;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      if (method !== "GET") calls.push({ method, path, body });
      const refusal = refuse[`${method} ${path}`];
      if (refusal) return ok({ error: { code: refusal[1] } }, refusal[0]);
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: structuredClone(state) });
      if (path === "/recordings/40/meeting_start") {
        state.status = "running";
        state.started_at = "2026-12-01T09:00:00+01:00";
        return ok({});
      }
      if (path === "/recordings/40/meeting_end") {
        state.status = "ended";
        return ok({});
      }
      if (method === "POST" && path === "/recordings/40/agenda_items") {
        const p = { ...point(next++, body.title || "Pause"), kind: body.kind, duration_minutes: body.duration_minutes };
        state.agenda.push(p);
        return ok({ agenda_item: p }, 201);
      }
      if (path === "/recordings/40/agenda_items/reorder") {
        const ids = (body.order as { id: number }[]).map((o) => o.id);
        state.agenda = ids.map((i) => state.agenda.find((p) => p.id === i)!);
        return ok({ agenda_items: state.agenda });
      }
      const postponed = path.match(/^\/recordings\/40\/agenda_items\/(\d+)\/postpone$/);
      if (postponed) {
        const p = state.agenda.find((x) => x.id === Number(postponed[1]))!;
        p.postponed_to = { date: "23 décembre 2026", url: "/app/meetings/41" };
        return ok({ agenda_item: p, postponed_to: { recording_id: 41, title: "Réunion d'équipe : décembre", starts_at: "2026-12-23T09:00:00+01:00" } });
      }
      if (method === "POST" && path === "/recordings/40/meeting_actions") {
        state.actions.push({ id: next++, body: body.body, assignees: [], assignee_ids: body.assignee_ids, added_by: null, state: "outstanding", carried: false, todo: null, no_access: null });
        return ok({}, 201);
      }
      const cover = path.match(/^\/recordings\/40\/agenda_items\/(\d+)\/cover$/);
      if (cover) {
        const p = state.agenda.find((x) => x.id === Number(cover[1]))!;
        p.state = method === "PATCH" ? "covered" : "pending";
        return ok({ agenda_item: p });
      }
      const item = path.match(/^\/recordings\/40\/agenda_items\/(\d+)$/);
      if (item && method === "PATCH") {
        const p = state.agenda.find((x) => x.id === Number(item[1]))!;
        Object.assign(p, { title: body.title, duration_minutes: body.duration_minutes, owner_id: body.owner_id });
        return ok({ agenda_item: p });
      }
      if (item && method === "DELETE") {
        state.agenda = state.agenda.filter((x) => x.id !== Number(item[1]));
        return ok(null, 204);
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

// A press: the control takes the focus, then the click, like a pointer or a key.
function press(el: HTMLElement) {
  el.focus();
  fireEvent.click(el);
}

const said = () => screen.getByTestId("meeting-announce");

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Meeting gestures", () => {
  it("the agenda card opens contextual help about organisers; point titles are bold", async () => {
    serve();
    renderPage();
    const card = await screen.findByTestId("meeting-agenda-card");
    const help = within(card).getByRole("button", { name: "À propos de l'ordre du jour" });
    fireEvent.click(help);
    expect(screen.getByTestId("aide-contextuelle-contenu")).toHaveTextContent(
      "L'ordre du jour est aux mains des organisateurs : il se met à jour en direct chez tout le monde. Un sujet à proposer ? Juste en dessous, « Propositions ».",
    );
    expect(within(screen.getByTestId("meeting-agenda")).getByRole("heading", { name: "Budget", level: 3 })).toHaveClass("font-bold");
  });

  it("whoever writes in the project finds « Modifier » in ···, which opens the v2 composer", async () => {
    serve();
    renderPage();
    press(await screen.findByTestId("meeting-organisation-trigger"));
    expect(await screen.findByRole("menuitem", { name: "Modifier" })).toHaveAttribute("href", "/events/40/edit");
  });

  it("an organizer starts then ends the meeting, the focus follows the control that replaces the one pressed", async () => {
    const calls = serve();
    renderPage();
    await screen.findByRole("heading", { name: "Ordre du jour" });
    // In the header beside ···, like « Terminer », never down in the agenda.
    const start = await screen.findByTestId("meeting-start-primary");
    expect(within(screen.getByTestId("agenda-section")).queryByTestId("meeting-start-primary")).toBeNull();
    expect(start.closest("header")).not.toBeNull();
    expect(start.compareDocumentPosition(screen.getByTestId("meeting-organisation-trigger")) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    press(start);
    await waitFor(() => expect(said()).toHaveTextContent("La réunion a démarré."));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Terminer la réunion"));
    expect(screen.getByTestId("meeting-columns")).toBeInTheDocument();
    expect(screen.getByTestId("meeting-running-since")).toBeInTheDocument();
    expect(screen.queryByTestId("meeting-start-primary")).toBeNull();
    expect(screen.getByTestId("meeting-end-primary")).toBeInTheDocument();

    press(screen.getByTestId("meeting-organisation-trigger"));
    expect(screen.queryByTestId("meeting-end")).toBeNull();
    expect(screen.queryByRole("menuitem", { name: "Terminer la réunion" })).toBeNull();
    fireEvent.keyDown(screen.getByRole("menu"), { key: "Escape" });

    press(screen.getByTestId("meeting-end-primary"));
    const confirm = within(screen.getByTestId("meeting-end-confirm"));
    await waitFor(() => expect(document.activeElement).toBe(confirm.getByRole("button", { name: "Oui, terminer" })));
    press(confirm.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Terminer la réunion"));

    // Escape in the confirmation is « Annuler ».
    press(screen.getByTestId("meeting-end-primary"));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Oui, terminer"));
    fireEvent.keyDown(document.activeElement!, { key: "Escape" });
    await waitFor(() => expect(screen.queryByTestId("meeting-end-confirm")).not.toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Terminer la réunion"));

    press(screen.getByTestId("meeting-end-primary"));
    press(await screen.findByRole("button", { name: "Oui, terminer" }));
    await waitFor(() => expect(said()).toHaveTextContent("La réunion est terminée"));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1 })));
    expect(screen.getByRole("heading", { name: "Compte rendu" })).toBeInTheDocument();
    expect(calls.map((c) => c.path)).toEqual(["/recordings/40/meeting_start", "/recordings/40/meeting_end"]);
  });

  it("adding a point: the quick add sits above the list; a missing title is an alert, read again on a repeat; each add is announced and the field keeps the focus", async () => {
    const calls = serve();
    renderPage();
    const form = within(await screen.findByTestId("point-add-form"));
    expect(screen.getByTestId("point-add-form").compareDocumentPosition(screen.getByTestId("meeting-agenda")) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(screen.queryByTestId("agenda-add-toggle")).toBeNull();
    const title = form.getByRole("textbox", { name: "Titre du point" });
    // The description is part of the quick add, and « Ajouter » closes the form.
    expect(screen.getByTestId("point-add-description")).toBeInTheDocument();
    const buttons = form.getAllByRole("button");
    expect(buttons.at(-1)).toHaveAccessibleName("Ajouter le point");

    press(form.getByRole("button", { name: "Ajouter le point" }));
    const first = await form.findByRole("alert");
    expect(first).toHaveTextContent("Donne un titre au point.");
    expect(title).toHaveAttribute("aria-invalid", "true");
    expect(title).toHaveAttribute("aria-describedby", first.id);
    await waitFor(() => expect(document.activeElement).toBe(title));
    press(form.getByRole("button", { name: "Ajouter le point" }));
    await waitFor(() => expect(form.getByRole("alert")).not.toBe(first));

    fireEvent.change(title, { target: { value: "Haie" } });
    const duration = form.getByRole("textbox", { name: "Durée (min)" });
    fireEvent.change(duration, { target: { value: "dix" } });
    press(form.getByRole("button", { name: "Ajouter le point" }));
    expect(await form.findByRole("alert")).toHaveTextContent("La durée se compte en minutes entières.");
    expect(document.activeElement).toBe(duration);

    fireEvent.change(duration, { target: { value: "15" } });
    fireEvent.change(form.getByRole("combobox", { name: "Porteur (optionnel)" }), { target: { value: "Tom" } });
    fireEvent.click(form.getByRole("option", { name: "Tom Exemple" }));
    fireEvent.submit(screen.getByTestId("point-add-form"));
    await waitFor(() => expect(said()).toHaveTextContent("« Haie » ajouté en fin d'ordre du jour."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/agenda_items", body: { kind: "point", title: "Haie", owner_id: 2, duration_minutes: 15 } });
    expect(title).toHaveValue("");
    expect(duration).toHaveValue("");
    expect(document.activeElement).toBe(title);
    expect(await within(screen.getByTestId("meeting-agenda")).findByRole("heading", { name: "Haie" })).toBeInTheDocument();

    // The same sentence twice is read twice: the region is emptied, then filled.
    fireEvent.change(title, { target: { value: "Haie" } });
    press(form.getByRole("button", { name: "Ajouter le point" }));
    await waitFor(() => expect(said()).toHaveTextContent(""));
    await waitFor(() => expect(said()).toHaveTextContent("« Haie » ajouté en fin d'ordre du jour."));
    expect(calls.filter((c) => c.method === "POST")).toHaveLength(2);
    // The time budget adds up what is planned.
    expect(await screen.findByTestId("agenda-total")).toHaveTextContent("15 min prévues");

    // A pause needs no title; Escape empties the line.
    press(form.getByRole("button", { name: "Pause" }));
    expect(form.getByRole("button", { name: "Pause" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.queryByTestId("point-add-description")).toBeNull();
    expect(form.getByRole("button", { name: "Ajouter la pause" })).toBeInTheDocument();
    const pauseTitle = form.getByRole("textbox", { name: "Titre de la pause (optionnel)" });
    fireEvent.change(pauseTitle, { target: { value: "Café" } });
    fireEvent.keyDown(pauseTitle, { key: "Escape" });
    expect(pauseTitle).toHaveValue("");
  });

  // On an ended meeting the agenda sits in a closed fold: open it as a person would.
  async function openAgendaFold() {
    const fold = await screen.findByTestId("meeting-fold-agenda");
    (fold as HTMLDetailsElement).open = true;
  }

  it("an ended meeting: an unfinished point becomes a task or goes to the next meeting; a covered one offers nothing", async () => {
    const calls = serve({}, { status: "ended", agenda: [{ ...point(1, "Budget"), state: "covered" }, { ...point(2, "Verger"), owner_id: 2 }] });
    renderPage();
    await openAgendaFold();
    const orchard = await screen.findByRole("button", { name: "En faire une tâche : « Verger »" });
    expect(screen.queryByRole("button", { name: /(prochaine|tâche) : « Budget »/ })).toBeNull();
    expect(screen.getAllByTestId("agenda-item-follow-up")).toHaveLength(1);

    press(orchard);
    await waitFor(() => expect(said()).toHaveTextContent("« Verger » est dans les tâches à ranger."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/meeting_actions", body: { body: "Verger", assignee_ids: [2] } });
    expect(await screen.findByTestId("agenda-item-tasked")).toHaveTextContent("Dans les tâches");

    press(screen.getByRole("button", { name: "Reporter à la prochaine : « Verger »" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Verger » est proposé à la prochaine réunion."));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/agenda_items/2/postpone" });
    const postponed = await screen.findByTestId("agenda-item-postponed");
    expect(postponed).toHaveTextContent("Reporté au 23 décembre 2026");
    expect(within(postponed).getByRole("link", { name: "23 décembre 2026" })).toHaveAttribute("href", "/meetings/41");
  });

  it("postponing without a next meeting says why", async () => {
    serve({ "POST /recordings/40/agenda_items/2/postpone": [422, "no_next_meeting"] }, { status: "ended" });
    renderPage();
    await openAgendaFold();
    press(await screen.findByRole("button", { name: "Reporter à la prochaine : « Verger »" }));
    expect(await screen.findByText(/Aucune prochaine réunion du même type n'est planifiée/)).toBeInTheDocument();
  });

  it("editing a point sends its fields and gives the focus back to « Modifier »", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: "Modifier « Budget »" }));
    const form = within(screen.getByTestId("point-edit-form"));
    fireEvent.change(form.getByRole("textbox", { name: "Titre du point" }), { target: { value: "Budget 2027" } });
    press(form.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Budget 2027 » est enregistré."));
    expect(calls.at(-1)).toMatchObject({ method: "PATCH", path: "/recordings/40/agenda_items/1", body: { title: "Budget 2027" } });
    // The description travels with the edit (emptied, it is cleared).
    expect(calls.at(-1)?.body).toHaveProperty("description");
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Modifier « Budget 2027 »"));
  });

  it("covering a point keeps the focus on its button and says so", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: "Marquer traité « Budget »" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Budget » est traité."));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Marquer à traiter « Budget »"));
    expect(screen.getByTestId("agenda-covered-count")).toHaveTextContent("1 sur 2 points traités");
    expect(calls.at(-1)).toMatchObject({ method: "PATCH", path: "/recordings/40/agenda_items/1/cover" });
  });

  it("reordering from the keyboard sends the whole order and keeps the focus on the grip", async () => {
    const calls = serve();
    renderPage();
    const handle = (title: string) => screen.getByRole("button", { name: `Réordonner « ${title} », flèche haut ou bas` });
    const budget = await screen.findByRole("button", { name: "Réordonner « Budget », flèche haut ou bas" });
    expect(screen.queryByRole("button", { name: /^Monter / })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /^Descendre / })).not.toBeInTheDocument();
    expect(budget).toHaveAttribute("aria-keyshortcuts", "ArrowUp ArrowDown");
    budget.focus();
    fireEvent.keyDown(budget, { key: "ArrowUp" });
    expect(calls.filter((c) => c.path.endsWith("/reorder"))).toHaveLength(0);

    const orchard = handle("Verger");
    orchard.focus();
    fireEvent.keyDown(orchard, { key: "ArrowDown" });
    await waitFor(() => expect(said()).toHaveTextContent("« Verger » descend en position 3 sur 3."));
    expect(calls.at(-1)?.body).toEqual({ order: [{ id: 1, position: 0 }, { id: 3, position: 1 }, { id: 2, position: 2 }] });
    const titles = () => within(screen.getByTestId("meeting-agenda")).getAllByRole("heading", { level: 3 }).map((h) => h.textContent);
    await waitFor(() => expect(titles()).toEqual(["Budget", "Pause", "Verger"]));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Réordonner « Verger », flèche haut ou bas"));
  });

  it("dragging a point by its handle onto another reorders the agenda", async () => {
    const calls = serve();
    renderPage();
    await screen.findByRole("heading", { name: "Verger", level: 3 });
    const agenda = screen.getByTestId("meeting-agenda");
    const rows = () => [...agenda.querySelectorAll<HTMLElement>("[data-agenda-id]")];
    const handles = () => [...agenda.querySelectorAll<HTMLElement>("[data-testid='agenda-drag-handle']")];
    expect(handles()).toHaveLength(3);
    const transfer = {
      types: [] as string[],
      data: {} as Record<string, string>,
      setData(t: string, v: string) {
        this.types.push(t);
        this.data[t] = v;
      },
      getData(t: string) {
        return this.data[t] ?? "";
      },
      effectAllowed: "",
      dropEffect: "",
      setDragImage: vi.fn(),
    };
    // Drop « Verger » (id 2) before « Budget » (id 1) → Verger, Budget, Pause.
    fireEvent.dragStart(handles()[1]!, { dataTransfer: transfer });
    expect(rows()[1]).toHaveClass("agenda-ligne-source");
    expect(document.documentElement).toHaveClass("agenda-grabbing");
    fireEvent.dragOver(rows()[0]!, { dataTransfer: transfer, clientY: 0 });
    expect(rows()[0]).toHaveAttribute("data-insertion", "avant");
    expect(screen.getByTestId("agenda-drop-placeholder")).toBeInTheDocument();
    fireEvent.drop(rows()[0]!, { dataTransfer: transfer });
    fireEvent.dragEnd(handles()[1]!, { dataTransfer: transfer });
    expect(document.documentElement).not.toHaveClass("agenda-grabbing");
    await waitFor(() => expect(said()).toHaveTextContent("« Verger » déplacé en position 1 sur 3."));
    expect(calls.at(-1)?.body).toEqual({ order: [{ id: 2, position: 0 }, { id: 1, position: 1 }, { id: 3, position: 2 }] });
    const titles = () => within(screen.getByTestId("meeting-agenda")).getAllByRole("heading", { level: 3 }).map((h) => h.textContent);
    await waitFor(() => expect(titles()).toEqual(["Verger", "Budget", "Pause"]));
  });

  it("removing a line asks first, then gives the focus to the agenda heading", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: "Modifier « Verger »" }));
    press(await screen.findByRole("button", { name: "Supprimer « Verger »" }));
    const group = await screen.findByRole("group", { name: "Supprimer cette ligne de l'ordre du jour ?" });
    const yes = within(group).getByRole("button", { name: "Oui, supprimer « Verger »" });
    await waitFor(() => expect(document.activeElement).toBe(yes));
    // Escape is « Non »: the question goes, the focus is back on « Supprimer ».
    fireEvent.keyDown(yes, { key: "Escape" });
    await waitFor(() => expect(screen.queryByRole("group", { name: "Supprimer cette ligne de l'ordre du jour ?" })).not.toBeInTheDocument());
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Supprimer « Verger »"));
    expect(calls.filter((c) => c.method === "DELETE")).toHaveLength(0);

    press(screen.getByRole("button", { name: "Supprimer « Verger »" }));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Oui, supprimer « Verger »"));
    press(document.activeElement as HTMLElement);
    await waitFor(() => expect(said()).toHaveTextContent("« Verger » est retiré de l'ordre du jour."));
    expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Ordre du jour" }));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/40/agenda_items/2" });
    await waitFor(() => expect(screen.queryByRole("heading", { name: "Verger" })).not.toBeInTheDocument());
  });

  it("a refusal is an alert that takes the focus, and a repeat is a new alert", async () => {
    serve({ "PATCH /recordings/40/agenda_items/1/cover": [403, "organizers_only"] });
    renderPage();
    press(await screen.findByRole("button", { name: "Marquer traité « Budget »" }));
    const alert = await screen.findByTestId("meeting-alert");
    expect(alert).toHaveTextContent("Seuls les organisateurs tiennent l'ordre du jour et l'état de la réunion.");
    expect(document.activeElement).toBe(alert);
    press(screen.getByRole("button", { name: "Marquer traité « Budget »" }));
    await waitFor(() => expect(screen.getByTestId("meeting-alert")).not.toBe(alert));
    expect(document.activeElement).toBe(screen.getByTestId("meeting-alert"));
  });
});
