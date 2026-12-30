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

const tab = (key: string, label: string, url: string) => ({ cle: key, libelle: label, url, compte: null, solde_cents: null });
const task = (id: number, title: string, extra: Partial<ProjectTask> = {}): ProjectTask => ({
  id, title, completed: false, due_on: null, completable: true, recurrence: null,
  assignees: [], sous_taches: null, commentaires: 0, notes: false, ...extra,
});

const WITH: SessionTasks = {
  id: 4,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [tab("inscrits", "Inscrit·es", "/app/academy/sessions/4"), tab("tasks", "Tâches", "/app/academy/sessions/4/tasks")],
    reglages: "/app/academy/sessions/4/settings",
  },
  can_write: true,
  can_enable: false,
  personnes: [{ id: 5, nom: "Julie Exemple" }, { id: 6, nom: "Tom Exemple" }],
  outil_url: "/app/projects/11/tasks",
  date: "2026-12-01",
  projet: { id: 11, name: "Concevoir sa forêt comestible", hub_id: 1, archived: false, read_only: false, outils: {} },
  todoset: {
    id: 100, title: "Tâches", listes_terminees_affichees: false,
    libres: { list_id: 101, taches: [task(11, "Réserver la salle")], terminees: [] },
    listes: [{ id: 200, title: "Avant le week-end", description: null, terminee: false, taches: [task(21, "Imprimer les feuilles", { due_on: "2027-01-05" })], groupes: [], terminees: [] }],
  },
};

const WITHOUT: SessionTasks = { ...WITH, can_enable: true, outil_url: null, todoset: null };

type Call = { url: string; method: string; body: unknown };

function stub({ data = WITH, echec: failure = false }: { data?: SessionTasks; echec?: boolean } = {}) {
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
          state = { ...structuredClone(WITH), todoset: { ...WITH.todoset!, libres: { list_id: null, taches: [], terminees: [] }, listes: [] } };
          return ok({ todoset_id: 100 }, 201);
        }
        if (path === "/my/academy/sessions/4/tasks") {
          state.todoset!.libres.taches.push(task(99, body.title));
          const absent = body.assignee_ids?.includes(6) ? { avertissement: "Tom Exemple est absent·e, de retour le 9 janv." } : {};
          return ok({ tache: { id: 99, title: body.title }, ...absent }, 201);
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
    fireEvent.change(within(form).getByRole("combobox", { name: "Pour" }), { target: { value: "6" } });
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
    stub({ data: WITHOUT, echec: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Activer les tâches" }));
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent("Tu ne fais que lire cette session"));
    await waitFocus("alert");
  });

  it("who only reads gets neither the add button nor the enable button", async () => {
    stub({ data: { ...WITHOUT, can_write: false, can_enable: false, personnes: [] } });
    renderPage();
    expect(await screen.findByText("La session n'a pas encore de liste de tâches.")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Activer les tâches" })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Ajouter une tâche" })).not.toBeInTheDocument();
  });
});
