import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";

const pt = (id: number, title: string, state: string, extra = {}) => ({ id, kind: "point", title, duration_minutes: 10, owner: null, owner_id: null, state, description_html: null, note_html: null, ...extra });

function serve(meeting: Record<string, unknown>) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => Promise.resolve(new Response(JSON.stringify(url.endsWith("/my/meetings/40") ? { meeting } : {}), { status: url.endsWith("/my/meetings/40") ? 200 : 404 }))),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/meetings/40/projection"] })} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Mode projection", () => {
  it("shows the current point big, what follows and the actions, without the app bar", async () => {
    serve({
      id: 40, title: "Réunion d'équipe", meeting_mode: true, status: "running", started_at: new Date(Date.now() - 600000).toISOString(),
      agenda: [pt(1, "Accueil", "covered"), pt(2, "Budget", "current", { note_html: "<p>On vote ce soir.</p>", current_since: new Date().toISOString() }), pt(3, "Verger", "pending"), pt(4, "Divers", "pending")],
      actions: [{ id: 1, body: "Envoyer le devis", assignees: ["Léa Martin"] }],
    });
    expect(await screen.findByTestId("projection-current-title")).toHaveTextContent("Budget");
    expect(screen.getByTestId("projection-position")).toHaveTextContent("Point 2 sur 4");
    expect(screen.getByTestId("projection-current-note")).toHaveTextContent("On vote ce soir.");
    expect(screen.getAllByTestId("projection-agenda-item").map((e) => e.textContent)).toEqual(["Verger10 min", "Divers10 min"]);
    expect(screen.getByTestId("projection-action")).toHaveTextContent("Envoyer le devis (Léa Martin)");
    expect(screen.getByTestId("projection-elapsed")).toHaveTextContent("En réunion depuis 10 min");
    expect(screen.queryByRole("navigation")).toBeNull();
  });

  it("says so before and after the meeting, and refuses an event that is no meeting", async () => {
    serve({ id: 40, title: "Réunion", meeting_mode: true, status: "ended", agenda: [], actions: [] });
    expect(await screen.findByTestId("projection-ended")).toBeInTheDocument();
    expect(screen.getByTestId("projection-no-current")).toHaveTextContent("Réunion terminée");
    expect(screen.getByTestId("projection-actions-empty")).toBeInTheDocument();
    cleanup();
    serve({ id: 40, title: "Journée", meeting_mode: false, agenda: [], actions: [] });
    expect(await screen.findByTestId("projection-not-meeting")).toBeInTheDocument();
  });
});
