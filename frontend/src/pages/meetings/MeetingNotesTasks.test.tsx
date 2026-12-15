import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MeetingAction, MeetingPage } from "../../api/meetings";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const action = (id: number, body: string, extra: Partial<MeetingAction> = {}): MeetingAction => ({
  id, body, assignees: [], assignee_ids: [], added_by: "Léa Martin", state: "outstanding", carried: false, todo: null, no_access: null, ...extra,
});

const BASE: MeetingPage = {
  event: { ics_url: "/schedule_entries/1/ical", google_sync: null, page: null, can_create_page: false, registrations: null, logistics: null, can_cancel: false, can_reinstate: false, can_resync_google: false },
  id: 40,
  title: "Réunion d'équipe : novembre",
  url_v1: "/schedule_entries/40",
  project: { id: 11, name: "Coordination", url: "/app/projets/11" },
  training_location: null,
  when_label: null, location: null, video_url: null, meeting_link_offer: null,
  meet_presence: false, notes_html: null, cancelled: null,
  meeting_mode: true,
  can_organize: false,
  can_write: true,
  owner_options: [],
  people: [{ id: 1, name: "Léa Martin" }, { id: 2, name: "Tom Exemple" }],
  status: "ended",
  type: null, previous: null, next: null,
  organizers: ["Léa Martin"], participants: ["Léa Martin", "Tom Exemple"], attendees: [],
  agenda: [],
  meeting_notes: [{ id: 5, author: "Tom Exemple", mine: false, html: "<p>Les notes de Tom</p>", updated_label: "1 décembre 2026 à 10:12" }],
  my_note: null,
  actions: [
    action(8, "Demander un second devis", { todo: { location: "Coordination · Réunion", list_id: 30, url: "/app/projets/11/todos/80" } }),
    action(9, "Arroser le verger"),
  ],
  task_targets: {
    projects: [{ id: 11, name: "Coordination" }, { id: 12, name: "Bureau" }],
    lists: [{ id: 30, label: "Coordination · Réunion" }, { id: 31, label: "Bureau · Suivis" }],
    list_projects: [{ id: 11, name: "Coordination" }, { id: 12, name: "Bureau" }],
  },
  minutes: null,
  minutes_gestures: null,
  creator: null, created_at: null, recurrence_label: null, ended_times: null, type_links: [], last_time: null, transcript: null,
  comments: [], comments_closed: false, can_comment: false, thread_separators: [], boosts: [], can_boost: false, proposals: null,
  subscription: { sentence: "Personne ne sera prévenu quand quelqu'un commentera.", subscribers: [], subscribed: false, can_subscribe: false, candidates: [] },
};

type Call = { method: string; path: string; body: unknown };

function serve(refuse: Record<string, [number, string]> = {}, base: MeetingPage = BASE) {
  const state: MeetingPage = structuredClone(base);
  const calls: Call[] = [];
  let next = 100;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(s === 204 ? null : JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(String(init.body)) : undefined;
      if (method !== "GET") calls.push({ method, path, body });
      const refus = refuse[`${method} ${path}`];
      if (refus) return ok({ error: { code: refus[1] } }, refus[0]);
      if (method === "GET" && path === "/my/meetings/40") return ok({ meeting: structuredClone(state) });
      if (method === "POST" && path === "/recordings/40/meeting_notes") {
        state.my_note = { id: 6, html: body.body, updated_label: "3 décembre 2026 à 14:00" };
        return ok({ meeting_note: { id: 6 } }, 201);
      }
      if (method === "POST" && path === "/recordings/40/meeting_actions") {
        const a = action(next++, body.body, { assignee_ids: body.assignee_ids, assignees: body.assignee_ids.map((i: number) => (i === 2 ? "Tom Exemple" : "Léa Martin")) });
        state.actions.push(a);
        return ok({ meeting_action: a }, 201);
      }
      const m = path.match(/^\/recordings\/40\/meeting_actions\/(\d+)(?:\/(\w+))?$/);
      if (m) {
        const a = state.actions.find((x) => x.id === Number(m[1]))!;
        if (m[2] === "done_inline") a.state = method === "POST" ? "done_inline" : "outstanding";
        else if (m[2] === "todo") a.todo = { location: "Bureau · Suivis", list_id: body.todolist_recording_id, url: null };
        else if (m[2] === "new_todolist") a.todo = { location: `Bureau · ${body.name}`, list_id: 99, url: null };
        else if (m[2] === "promote") a.todo = { location: "Bureau · Suivis", list_id: body.todolist_recording_id, url: null };
        else if (method === "PATCH") Object.assign(a, { body: body.body, assignee_ids: body.assignee_ids });
        else if (method === "DELETE") {
          state.actions = state.actions.filter((x) => x.id !== a.id);
          return ok(null, 204);
        }
        return ok({ meeting_action: a });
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

function choose(scope: ReturnType<typeof within>, combobox: string, option: string) {
  fireEvent.change(scope.getByRole("combobox", { name: combobox }), { target: { value: option.slice(0, 3) } });
  fireEvent.click(scope.getByRole("option", { name: option }));
}

afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe("Meeting notes", () => {
  it("my note is written in the rich editor and autosaved after a pause; others' notes are read", async () => {
    const calls = serve();
    renderPage();
    const editeur = await screen.findByRole("textbox", { name: "Mes notes" });
    expect(screen.getByTestId("meeting-note-status")).toHaveTextContent("Tape, c'est enregistré tout seul.");
    expect(screen.getByTestId("meeting-note-status")).not.toHaveTextContent("Visible par les participants");
    expect(screen.queryByRole("button", { name: "Enregistrer maintenant" })).not.toBeInTheDocument();
    const aide = screen.getByRole("button", { name: "À propos des notes de séance" });
    fireEvent.click(aide);
    expect(screen.getByTestId("aide-contextuelle-contenu")).toHaveTextContent(
      "Les notes de chaque participant sont visibles par tout le monde. Tes notes ne sont pas privées.",
    );
    fireEvent.keyDown(document, { key: "Escape" });
    expect(screen.queryByTestId("aide-contextuelle-contenu")).not.toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Notes de Tom Exemple" })).toBeInTheDocument();
    editeur.innerHTML = "<p>On garde l'enveloppe.</p>";
    fireEvent.input(editeur);
    expect(screen.getByText(/Pas encore enregistré/)).toBeInTheDocument();
    await waitFor(() => expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/meeting_notes", body: { body: "<p>On garde l'enveloppe.</p>" } }), { timeout: 3000 });
    expect(screen.getByTestId("meeting-note-status")).toHaveTextContent("Enregistré à l'instant.");
  });

  // ISC-1093 : « une sauvegarde de fond ne vide jamais une note ». Quitter la page sans
  // avoir touché à la note n'écrit RIEN (le serveur garde la sienne) ; quitter avec une
  // frappe en attente la laisse partir, et vider reste un geste que l'on fait.
  it("leaving the page with a note I did not touch writes nothing, so nothing can empty it", async () => {
    const calls = serve({}, { ...BASE, my_note: { id: 6, html: "<p>Prévoir le second devis.</p>", updated_label: "1 décembre 2026 à 10:12" } });
    renderPage();
    const editeur = await screen.findByRole("textbox", { name: "Mes notes" });
    expect(editeur).toHaveTextContent("Prévoir le second devis.");
    cleanup();
    await new Promise((r) => setTimeout(r, 400));
    expect(calls.filter((c) => c.path === "/recordings/40/meeting_notes")).toEqual([]);
  });

  it("leaving with typing still pending sends those last words, not an empty note", async () => {
    const calls = serve({}, { ...BASE, my_note: { id: 6, html: "<p>Avant.</p>", updated_label: "1 décembre 2026 à 10:12" } });
    renderPage();
    const editeur = await screen.findByRole("textbox", { name: "Mes notes" });
    editeur.innerHTML = "<p>Avant, puis la suite.</p>";
    fireEvent.input(editeur);
    cleanup();
    await waitFor(() => expect(calls.filter((c) => c.path === "/recordings/40/meeting_notes").length).toBeGreaterThan(0));
    const envoyes = calls.filter((c) => c.path === "/recordings/40/meeting_notes").map((c) => (c.body as { body: string }).body);
    expect(envoyes.every((b) => b.includes("la suite"))).toBe(true);
  });

  it("typing saves on its own after a pause; a failure is said without taking the caret", async () => {
    const calls = serve({ "POST /recordings/40/meeting_notes": [500, "unknown"] });
    renderPage();
    const editeur = await screen.findByRole("textbox", { name: "Mes notes" });
    editeur.focus();
    editeur.innerHTML = "<p>Premier jet</p>";
    fireEvent.input(editeur);
    await waitFor(() => expect(calls).toHaveLength(1), { timeout: 3000 });
    const alerte = await screen.findByTestId("meeting-note-error");
    expect(alerte).toHaveTextContent("Ta note n'a pas pu être enregistrée");
    expect(document.activeElement).toBe(editeur);
    expect(editeur).toHaveAttribute("aria-describedby", expect.stringContaining("my-note-error"));
  });

  it("a reader reads every note and gets no editor", async () => {
    serve({}, { ...BASE, can_write: false, task_targets: null, people: [] });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Notes de Tom Exemple", level: 3 })).toBeInTheDocument();
    expect(screen.queryByRole("textbox", { name: "Mes notes" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Ajouter une tâche|Ranger|Réglé/ })).not.toBeInTheDocument();
  });
});

describe("Meeting tasks", () => {
  it("adding a task: an empty one is an alert on the field; each add is announced and the form stays open", async () => {
    const calls = serve();
    renderPage();
    expect(await screen.findByRole("heading", { name: "Le tri des tâches" })).toBeInTheDocument();
    const ajouter = screen.getByRole("button", { name: "Ajouter une tâche" });
    expect(ajouter).toHaveClass("bg-vert-action", "rounded-icone");
    press(ajouter);
    const form = within(screen.getByTestId("task-add-form"));
    const champ = form.getByRole("textbox", { name: "Description de la tâche" });
    await waitFor(() => expect(document.activeElement).toBe(champ));
    press(form.getByRole("button", { name: "Ajouter" }));
    const premiere = await form.findByRole("alert");
    expect(premiere).toHaveTextContent("Décris la tâche.");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveAttribute("aria-describedby", premiere.id);
    press(form.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(form.getByRole("alert")).not.toBe(premiere));

    fireEvent.change(champ, { target: { value: "Commander les plants" } });
    expect(champ).not.toHaveAttribute("aria-invalid");
    choose(form, "Projet (optionnel)", "Bureau");
    choose(form, "Porteur (optionnel)", "Tom Exemple");
    press(form.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Commander les plants » est ajoutée aux tâches."));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/meeting_actions", body: { body: "Commander les plants", assignee_ids: [2], project_id: 12 } });
    expect(champ).toHaveValue("");
    expect(document.activeElement).toBe(champ);
    expect(await within(screen.getByTestId("meeting-tasks")).findByText("Commander les plants")).toBeInTheDocument();
    fireEvent.keyDown(champ, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Ajouter une tâche"));
  });

  it("settling in session keeps the focus on its button, and undoing it too", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: "Réglé en séance : « Arroser le verger »" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Arroser le verger » est réglé en séance."));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Annuler « réglé en séance »"));
    expect(calls.at(-1)).toMatchObject({ method: "POST", path: "/recordings/40/meeting_actions/9/done_inline" });
    press(document.activeElement as HTMLElement);
    await waitFor(() => expect(said()).toHaveTextContent("n'est plus réglé en séance"));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/40/meeting_actions/9/done_inline" });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Réglé en séance : « Arroser le verger »"));
  });

  it("filing a born task moves it to the chosen list; a new list needs a name", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: "Ranger la tâche « Demander un second devis »" }));
    const form = within(screen.getByTestId("task-file-form"));
    expect(form.getByText("Aujourd'hui dans Coordination · Réunion.")).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Dans une liste existante"));
    choose(form, "Projet et liste", "Bureau · Suivis");
    press(form.getByRole("button", { name: "Ranger ici" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Demander un second devis » est rangée dans Bureau · Suivis."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/meeting_actions/8/todo", body: { todolist_recording_id: 31 } });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Ranger la tâche « Demander un second devis »"));

    press(screen.getByRole("button", { name: "Ranger la tâche « Demander un second devis »" }));
    const form2 = within(screen.getByTestId("task-file-form"));
    press(form2.getByRole("radio", { name: "Dans une nouvelle liste" }));
    press(form2.getByRole("button", { name: "Ranger ici" }));
    const nom = form2.getByRole("textbox", { name: "Nom de la liste" });
    expect(await form2.findByRole("alert")).toHaveTextContent("Donne un nom à la nouvelle liste.");
    expect(nom).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(document.activeElement).toBe(nom));
    fireEvent.change(nom, { target: { value: "Rentrée 2026" } });
    choose(form2, "Dans quel projet ?", "Bureau");
    press(form2.getByRole("button", { name: "Ranger ici" }));
    await waitFor(() => expect(said()).toHaveTextContent("la nouvelle liste « Rentrée 2026 »"));
    expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/meeting_actions/8/new_todolist", body: { project_id: 12, name: "Rentrée 2026" } });
  });

  it("a task not born yet is promoted with its assignee and an optional date", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: "En faire une tâche « Arroser le verger »" }));
    const form = within(screen.getByTestId("task-file-form"));
    choose(form, "Projet et liste", "Bureau · Suivis");
    choose(form, "Assignée à", "Tom Exemple");
    press(form.getByRole("button", { name: "Créer la tâche" }));
    await waitFor(() => expect(calls.at(-1)).toEqual({ method: "POST", path: "/recordings/40/meeting_actions/9/promote", body: { todolist_recording_id: 31, assignee_id: 2, due_on: null } }));
  });

  it("editing a task: its text and its people, a person removed hands the focus on", async () => {
    const calls = serve(undefined, { ...BASE, actions: [action(9, "Arroser le verger", { assignee_ids: [1, 2], assignees: ["Léa Martin", "Tom Exemple"] })] });
    renderPage();
    press(await screen.findByRole("button", { name: "Modifier « Arroser le verger »" }));
    const form = within(screen.getByTestId("task-edit-form"));
    press(form.getByRole("button", { name: "Retirer Léa Martin" }));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Retirer Tom Exemple"));
    fireEvent.change(form.getByRole("textbox", { name: "Description de la tâche" }), { target: { value: "Arroser le verger samedi" } });
    press(form.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(said()).toHaveTextContent("« Arroser le verger samedi » est enregistrée."));
    expect(calls.at(-1)).toEqual({ method: "PATCH", path: "/recordings/40/meeting_actions/9", body: { body: "Arroser le verger samedi", assignee_ids: [2] } });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Modifier « Arroser le verger samedi »"));
  });

  it("removing a task names the task going to the trash; Escape keeps it", async () => {
    const calls = serve();
    renderPage();
    press(await screen.findByRole("button", { name: "Supprimer « Demander un second devis »" }));
    const groupe = screen.getByRole("group", { name: "Supprimer cette tâche ?" });
    expect(within(groupe).getByText("La tâche créée dans Coordination · Réunion sera mise à la corbeille.")).toBeInTheDocument();
    const oui = within(groupe).getByRole("button", { name: "Oui, supprimer « Demander un second devis »" });
    await waitFor(() => expect(document.activeElement).toBe(oui));
    fireEvent.keyDown(oui, { key: "Escape" });
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Supprimer « Demander un second devis »"));
    press(screen.getByRole("button", { name: "Supprimer « Demander un second devis »" }));
    press(await screen.findByRole("button", { name: "Oui, supprimer « Demander un second devis »" }));
    await waitFor(() => expect(said()).toHaveTextContent("est supprimée, sa tâche est à la corbeille."));
    expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Le tri des tâches" }));
    expect(calls.at(-1)).toMatchObject({ method: "DELETE", path: "/recordings/40/meeting_actions/8" });
  });

  it("a refusal is an alert that takes the focus, and a repeat is a new alert", async () => {
    serve({ "PATCH /recordings/40/meeting_actions/8/todo": [422, "project_off_limits"] });
    renderPage();
    press(await screen.findByRole("button", { name: "Ranger la tâche « Demander un second devis »" }));
    const ranger = () => within(screen.getByTestId("task-file-form")).getByRole("button", { name: "Ranger ici" });
    press(ranger());
    const alerte = await screen.findByTestId("meeting-alert");
    expect(alerte).toHaveTextContent("Ce projet n'accepte pas de tâche de ta part");
    expect(document.activeElement).toBe(alerte);
    press(ranger());
    await waitFor(() => expect(screen.getByTestId("meeting-alert")).not.toBe(alerte));
    expect(document.activeElement).toBe(screen.getByTestId("meeting-alert"));
  });
});

