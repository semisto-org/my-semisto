import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { SessionTasks } from "../../api/academySessionTasks";
import type { ProjectTask } from "../../api/projectTodoset";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { waitFocus } from "../../test/waitFor";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url, account: null, balance_cents: null });
const task = (id: number, title: string, extra: Partial<ProjectTask> = {}): ProjectTask => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], subtasks: null, comments: 0, notes: false, ...extra,
});

const WITH: SessionTasks = {
  id: 4,
  header: {
    session: {
      project_id: 11, name: "Concevoir sa forêt comestible", track: { key: "open", label: "Inscriptions ouvertes" }, type: null,
      from: "2027-01-09", until: "2027-01-10", location: "Les 4 Sources", facilitators: [], canceled: false, day_of: null,
    },
    tabs: [tab("inscrits", "Inscrit·es", "/app/academy/sessions/4"), tab("tasks", "Tâches", "/app/academy/sessions/4/tasks")],
    settings: "/app/academy/sessions/4/settings",
  },
  can_write: true,
  can_enable: false,
  people: [{ id: 5, name: "Julie Exemple" }, { id: 6, name: "Tom Exemple" }],
  tool_url: "/app/projects/11/tasks",
  date: "2026-12-01",
  project: { id: 11, name: "Concevoir sa forêt comestible", hub_id: 1, archived: false, read_only: false, tools: {} },
  todoset: {
    id: 100, title: "Tâches", shown_finished_lists: false,
    free: { list_id: 101, tasks: [task(11, "Réserver la salle")], completed: [] },
    lists: [{ id: 200, title: "Avant le week-end", description: null, finished: false, tasks: [task(21, "Imprimer les feuilles", { due_on: "2027-01-05" })], groups: [], completed: [] }],
  },
};

const WITHOUT: SessionTasks = { ...WITH, can_enable: true, tool_url: null, todoset: null };

type Call = { url: string; method: string; body: unknown };

function stub({ data = WITH, failure = false }: { data?: SessionTasks; failure?: boolean } = {}) {
  const calls: Call[] = [];
  let state = structuredClone(data);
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
        const body = init.body ? JSON.parse(String(init.body)) : undefined;
        calls.push({ url: path, method, body });
        if (failure) return ok({ error: { code: "read_only_project" } }, 403);
        if (path.endsWith("/tasks/seed")) {
          state = { ...structuredClone(WITH), todoset: { ...WITH.todoset!, free: { list_id: null, tasks: [], completed: [] }, lists: [] } };
          return ok({ todoset_id: 100 }, 201);
        }
        if (path === "/my/academy/sessions/4/tasks") {
          state.todoset!.free.tasks.push(task(99, body.title));
          const absent = body.assignee_ids?.includes(6) ? { warning: "Tom Exemple est absent·e, de retour le 9 janv." } : {};
          return ok({ task: { id: 99, title: body.title }, ...absent }, 201);
        }
        return ok({});
      }
      if (path === "/my/academy/sessions/4/tasks") return ok({ academy_session_tasks: state });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls };
}

function renderPage(entry = "/academy/sessions/4/tasks") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Academy, l'onglet Tâches d'une session", () => {
  it("reads the session's lists like a project's, and links the whole tool", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { name: "Tâches", level: 2 })).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Imprimer les feuilles" })).toBeInTheDocument();
    expect(screen.getByRole("checkbox", { name: "Réserver la salle" })).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Ouvrir l'outil Tâches" })).toBeNull();
    expect(screen.getByRole("link", { name: "Organisation" })).toHaveAttribute("aria-current", "page");
  });

  it("is the one list of the activity: groups in cards, what is done in place, where a task comes from", async () => {
    const list = WITH.todoset!.lists[0]!;
    stub({
      data: {
        ...WITH,
        todoset: {
          ...WITH.todoset!,
          lists: [
            {
              ...list,
              tasks: [...list.tasks, task(22, "Chercher un verger", { origin: { kind: "meeting", on: "2026-12-15" }, assignees: [{ id: 5, name: "Julie Exemple" }] }), task(23, "Annoncer", { origin: { kind: "workflow", on: null } })],
              completed: [task(24, "Fixer la date", { completed: true })],
            },
          ],
        },
      },
    });
    renderPage();
    expect(await screen.findByTestId("session-tasks-progress")).toHaveTextContent("1 faite sur 5");
    expect(screen.getByTestId("session-tasks-single")).toHaveTextContent("La même liste se trouve dans Tâches. Cette activité n'en a pas d'autre.");
    const group = screen.getByRole("region", { name: "Avant le week-end" });
    expect(within(group).getByText("3 à faire")).toBeInTheDocument();
    expect(within(group).getByText("Décidée en réunion le 15 décembre")).toBeInTheDocument();
    expect(within(group).getByText("Ajoutée par le workflow")).toBeInTheDocument();
    expect(within(group).getByRole("img", { name: "Assignée à Julie Exemple" })).toBeInTheDocument();
    expect(within(group).getByRole("checkbox", { name: "Fixer la date" })).toBeChecked();
    expect(within(screen.getByRole("region", { name: "Général" })).getByText("1 à faire")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Nouveau groupe" })).toBeInTheDocument();
    expect(screen.queryByText("Nouvelle liste")).toBeNull();
    expect(screen.getByRole("link", { name: "Annoncer" })).toHaveAttribute("href", "/projects/11/todos/23?from=activity-4");
  });

  it("adds a task with its due date and who it is for, announces it and gives the focus back", async () => {
    const { calls } = stub();
    renderPage();
    const add = await screen.findByRole("button", { name: "Ajouter une tâche" });
    fireEvent.click(add);
    const form = screen.getByTestId("session-task-form");
    await waitFor(() => expect(within(form).getByRole("textbox", { name: "Tâche" })).toHaveFocus());

    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Écris ce qu'il faut faire.");
    expect(within(form).getByRole("textbox", { name: "Tâche" })).toHaveAttribute("aria-invalid", "true");
    const first = within(form).getByRole("alert");
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(within(form).getByRole("alert")).not.toBe(first));
    expect(within(form).getByRole("alert")).toHaveTextContent("Écris ce qu'il faut faire.");

    fireEvent.change(within(form).getByRole("textbox", { name: "Tâche" }), { target: { value: " Prévoir le pique-nique " } });
    fireEvent.change(within(form).getByLabelText("Échéance"), { target: { value: "2027-01-08" } });
    const who = within(form).getByRole("combobox", { name: "Pour" });
    fireEvent.click(who);
    fireEvent.change(who, { target: { value: "tom" } });
    fireEvent.click(within(form).getByRole("option", { name: "Tom Exemple" }));
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter" }));

    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent("Tâche ajoutée : Prévoir le pique-nique. Tom Exemple est absent·e, de retour le 9 janv."));
    expect(calls).toEqual([{ url: "/my/academy/sessions/4/tasks", method: "POST", body: { title: "Prévoir le pique-nique", due_on: "2027-01-08", assignee_ids: [6] } }]);
    await waitFocus("button", { name: "Ajouter une tâche" });
    expect(await screen.findByRole("checkbox", { name: "Prévoir le pique-nique" })).toBeInTheDocument();

    // La même tâche une seconde fois : l'annonce se vide puis revient, pour être relue.
    fireEvent.click(screen.getByRole("button", { name: "Ajouter une tâche" }));
    const still = screen.getByTestId("session-task-form");
    fireEvent.change(within(still).getByRole("textbox", { name: "Tâche" }), { target: { value: "Prévoir le pique-nique" } });
    fireEvent.click(within(still).getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent(/^$/));
    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent("Tâche ajoutée : Prévoir le pique-nique."));
  });

  it("Escape closes the form and returns to the button", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter une tâche" }));
    const field = within(screen.getByTestId("session-task-form")).getByRole("textbox", { name: "Tâche" });
    fireEvent.keyDown(field, { key: "Escape" });
    await waitFocus("button", { name: "Ajouter une tâche" });
    expect(screen.queryByTestId("session-task-form")).not.toBeInTheDocument();
  });

  it("a session without the tool offers to enable it; the focus then goes to the title", async () => {
    const { calls } = stub({ data: WITHOUT });
    renderPage();
    expect(await screen.findByText("La session n'a pas encore de liste de tâches.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter une tâche" })).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Activer les tâches" }));
    await waitFor(() => expect(screen.getByTestId("taches-annonce")).toHaveTextContent("Les tâches sont activées pour cette session."));
    await waitFocus("heading", { name: "Tâches", level: 2 });
    expect(await screen.findByRole("button", { name: "Ajouter une tâche" })).toBeInTheDocument();
    expect(calls.map((a) => a.url)).toEqual(["/my/academy/sessions/4/tasks/seed"]);
  });

  it("enabling refused: an alert that takes the focus", async () => {
    stub({ data: WITHOUT, failure: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Activer les tâches" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Tu ne fais que lire cette session"));
    await waitFocus("alert");
  });

  it("who only reads gets neither the add button nor the enable button", async () => {
    stub({ data: { ...WITHOUT, can_write: false, can_enable: false, people: [] } });
    renderPage();
    expect(await screen.findByText("La session n'a pas encore de liste de tâches.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Activer les tâches" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter une tâche" })).not.toBeInTheDocument();
  });
});
