import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../App";
import { TasksPanel } from "./TasksPanel";

// The Tasks panel of the My Bar: each title must open the same page as
// « Mes tâches » (React todo detail when available, otherwise the v1 door).

const task = (id: number, title: string, extra: Record<string, unknown> = {}) => ({
  id,
  title,
  type: "Todo",
  due_on: "2026-12-01",
  project: "Verger",
  project_id: 7,
  hub_id: 1,
  list: null,
  prioritaire: false,
  completable: true,
  ...extra,
});

function serve(tasks: ReturnType<typeof task>[]) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      if (String(url).endsWith("/my/tasks")) {
        return json({
          my_tasks: {
            date: "2026-12-01",
            hubs: [{ id: 1, name: "Semisto Wallonie" }],
            taches: tasks,
            rappels: [],
          },
        });
      }
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
}

function renderPanel() {
  const router = createMemoryRouter(
    [
      { path: "/", element: <TasksPanel onDone={() => undefined} /> },
      { path: "/projects/:id/todos/:todoId", element: <p>Détail tâche</p> },
    ],
    { initialEntries: ["/"] },
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Tasks panel of the My Bar", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("the title of a React to-do links to /projects/:id/todos/:todoId (same as Mes tâches)", async () => {
    serve([
      task(21, "Confirmer les outils", { lien: "/projects/7/todos/21", in_todoset: true }),
      task(22, "Préparer le terrain", { in_todoset: true, project_id: 7 }),
      task(23, "Action de rétro", { project_id: 7, in_todoset: false }),
    ]);
    renderPanel();
    const list = await screen.findByRole("list", { name: "Pour aujourd'hui" });
    expect(within(list).getByRole("link", { name: "Confirmer les outils" })).toHaveAttribute("href", "/projects/7/todos/21");
    expect(within(list).getByRole("link", { name: "Préparer le terrain" })).toHaveAttribute("href", "/projects/7/todos/22");
    expect(within(list).getByRole("link", { name: "Action de rétro" })).toHaveAttribute("href", "/open/recording/23");
  });

  it("« Toutes » lists every open task, dated first by due date, undated last", async () => {
    serve([
      task(31, "Sans date", { due_on: null }),
      task(32, "Dans un mois", { due_on: "2027-01-05" }),
      task(33, "Aujourd'hui même", { due_on: "2026-12-01" }),
      task(34, "Prioritaire", { due_on: null, prioritaire: true }),
    ]);
    renderPanel();
    const chip = await screen.findByRole("button", { name: /Toutes/ });
    expect(chip).toHaveTextContent("3");
    expect(screen.queryByText("Dans un mois")).not.toBeInTheDocument();
    chip.click();
    const list = await screen.findByRole("list", { name: "Toutes" });
    const titles = within(list).getAllByRole("link").map((a) => a.textContent);
    expect(titles).toEqual(["Aujourd'hui même", "Dans un mois", "Sans date"]);
    expect(chip).toHaveAttribute("aria-pressed", "true");
  });
});
