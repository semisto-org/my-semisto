import { QueryClientProvider } from "@tanstack/react-query";
import { act, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "./App";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

function renderAt(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => vi.unstubAllGlobals());

describe("App", () => {
  it("garde l'accès aux écrans v1 depuis la navigation", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/");
    const projets = screen.getAllByRole("link", { name: "Projets" })[0];
    expect(projets?.getAttribute("href")).toBe("/projets");
    expect(screen.getAllByRole("link", { name: "Agenda" })[0]?.getAttribute("href")).toBe("/agenda");
    expect(screen.getAllByRole("link", { name: "Recherche" })[0]?.getAttribute("href")).toBe("/recherche");
  });

  it("dit quand une page n'existe pas", () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/nulle-part");
    expect(screen.getByRole("heading", { name: "Page introuvable" })).toBeInTheDocument();
  });

  it("le message laissé par un geste se dit à l'arrivée, puis s'efface en quittant la page, même en y revenant", async () => {
    vi.stubGlobal("fetch", vi.fn().mockImplementation(() => Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }))));
    const router = renderAt("/nulle-part");
    const message = "« Session test » est à la corbeille du hub. Un admin peut l'en ressortir depuis l'Adminland.";
    await act(() => router.navigate("/ailleurs", { state: { message } }));
    const region = screen.getByTestId("message-navigation");
    await waitFor(() => expect(region).toHaveTextContent(message));
    expect(region).toHaveAttribute("aria-live", "polite");
    await waitFor(() => expect(router.state.location.state).toBeNull());
    await act(() => router.navigate("/autre-part"));
    expect(screen.getByTestId("message-navigation")).toHaveTextContent("");
    await act(() => router.navigate(-1));
    expect(router.state.location.pathname).toBe("/ailleurs");
    expect(screen.getByTestId("message-navigation")).toHaveTextContent("");
  });
});
