import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// « Mes hubs » : le sélecteur de hub de la v1 (`/hubs`) dans l'app. Hubs fictifs.

const HUBS = [
  { id: 2, name: "Semisto Catalunya", role: "member", default: false },
  { id: 1, name: "Semisto Wallonie", role: "admin", default: true },
];

const me = (current: number) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: current, name: HUBS.find((h) => h.id === current)!.name },
    hubs: HUBS.map((h) => ({ ...h, default: h.id === current })),
    grants: [],
  },
});

type Call = { url: string; method: string; body?: unknown };

function stub({ refusal: refusal = false }: { refusal?: boolean } = {}) {
  const calls: Call[] = [];
  let current = 1;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(current));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method === "PUT" && url.endsWith("/my/current_hub")) {
        if (refusal) return ok({ error: { code: "not_a_member" } }, 404);
        current = (JSON.parse(String(init?.body)) as { hub_id: number }).hub_id;
        return ok({ current_hub: { id: current, name: "x" } });
      }
      return ok({});
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/hubs"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Mes hubs", () => {
  it("liste les hubs par nom, marque le hub courant et n'offre le choix que pour les autres", async () => {
    stub();
    renderPage();
    const list = await screen.findByTestId("hub-list");
    const rows = within(list).getAllByRole("listitem");
    expect(rows.map((l) => l.textContent)).toEqual(["Semisto CatalunyaChoisir", "Semisto WallonieHub courant"]);
    expect(within(list).getByRole("button", { name: "Choisir le hub Semisto Catalunya" })).toBeInTheDocument();
    expect(within(list).queryByRole("button", { name: "Choisir le hub Semisto Wallonie" })).toBeNull();
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Mes hubs" })).toHaveFocus());
  });

  it("choisir un hub le pose dans la session, l'annonce et rend le focus au titre", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Choisir le hub Semisto Catalunya" }));
    await waitFor(() => expect(screen.getAllByRole("status").some((n) => n.textContent === "Hub courant : Semisto Catalunya.")).toBe(true));
    expect(calls.find((a) => a.method === "PUT")).toMatchObject({ url: "/api/v1/my/current_hub", body: { hub_id: 2 } });
    // Le hub courant a changé après la relecture de « me ».
    await waitFor(() => expect(within(screen.getByTestId("hub-list")).getByRole("button", { name: "Choisir le hub Semisto Wallonie" })).toBeInTheDocument());
    expect(screen.getByRole("heading", { level: 1, name: "Mes hubs" })).toHaveFocus();
  });

  it("un hub qu'on a quitté se dit, sans rien changer", async () => {
    stub({ refusal: true });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Choisir le hub Semisto Catalunya" }));
    expect(await screen.findByTestId("hubs-erreur")).toHaveTextContent("Tu n'es plus membre de « Semisto Catalunya ».");
  });
});
