import { QueryClientProvider } from "@tanstack/react-query";
import { render, screen } from "@testing-library/react";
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
  return render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => vi.unstubAllGlobals());

describe("App", () => {
<<<<<<< HEAD
=======
  it("accueille la personne par son prénom et nomme ses hubs", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/");
    expect(await screen.findByRole("heading", { name: "Bonjour Léa" })).toBeInTheDocument();
    expect(screen.getByText(/2 hubs : Semisto Wallonie, Semisto Catalunya/)).toBeInTheDocument();
  });

>>>>>>> ab22b7435764e1366692d74b31c2016be9d0028d
  it("garde l'accès aux écrans v1 depuis la navigation", async () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/");
    const agenda = screen.getAllByRole("link", { name: "Agenda" })[0];
    expect(agenda?.getAttribute("href")).toBe("/calendar");
  });

  it("dit quand une page n'existe pas", () => {
    vi.stubGlobal("fetch", vi.fn().mockResolvedValue(new Response(JSON.stringify(ME), { status: 200 })));
    renderAt("/nulle-part");
    expect(screen.getByRole("heading", { name: "Page introuvable" })).toBeInTheDocument();
  });
});
