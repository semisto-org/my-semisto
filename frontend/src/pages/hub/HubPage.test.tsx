import { QueryClientProvider } from "@tanstack/react-query";
import { render, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";

// The per-hub page is gone: `/hubs/:id` lands on Accueil, where every hub's
// life lives. Keep this redirect so old bookmarks and rail links do not 404.

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
    member_space: true,
  },
};

const HOME = {
  date: "2026-12-02",
  hubs: [{ id: 1, name: "Semisto Wallonie" }],
  directory_invitation: null,
  can_act: null,
  week: null,
  projects: null,
  hub: null,
  you: null,
  feedback: null,
};

afterEach(() => vi.unstubAllGlobals());

describe("HubPage redirect", () => {
  it("envoie /hubs/:id vers l'Accueil", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string) => {
        const body = url.endsWith("/home") ? { home: HOME } : url.endsWith("/me") ? ME : null;
        return Promise.resolve(
          body
            ? new Response(JSON.stringify(body), { status: 200 })
            : new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }),
        );
      }),
    );
    const router = createMemoryRouter(routes, { initialEntries: ["/hubs/1"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    await waitFor(() => expect(router.state.location.pathname).toBe("/"));
  });
});
