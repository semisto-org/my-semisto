import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { Decision, DecisionRegister } from "../api/decisions";
import { makeQueryClient, routes } from "../app/App";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const decision = (extra: Partial<Decision>): Decision => ({
  id: 1, key: "d1", subject: "Marché de Noël relancé", outcome: "En 2027", minutes_line: null, recording_id: 40, meeting: "Conseil de décembre", meeting_type_id: 3,
  meeting_type: "Conseil", date: "2026-12-18", pole_id: 7, pole: "Academy", pole_key: "academy", own_pole_id: null, meeting_pole: "Academy", owner_id: null, owner: null,
  superseded_by: null, can_write: true, ...extra,
});

const REGISTER: DecisionRegister = {
  decisions: [
    decision({}),
    decision({ id: null, key: "m31-a", subject: "Le marché est annulé", outcome: null, minutes_line: "Le marché est annulé", recording_id: 31, meeting: "Conseil de septembre", date: "2026-09-02" }),
    decision({ id: 5, key: "d5", subject: "Trois immersions", recording_id: 31, meeting: "Conseil de septembre", date: "2026-09-02", owner_id: 2, owner: "Tom Exemple", superseded_by: { id: 1, subject: "Marché de Noël relancé" }, can_write: false }),
  ],
  poles: [{ id: 7, name: "Academy" }],
  people: [{ id: 2, name: "Tom Exemple" }],
  meeting_types: [{ id: 3, name: "Conseil" }],
};

function serve() {
  const calls: { method: string; path: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const ok = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return ok(ME);
      const empty = answerEmptyTableOfContents(url);
      if (empty) return empty;
      const path = url.replace(/^\/api\/v1/, "");
      const method = init.method ?? "GET";
      if (method !== "GET") {
        calls.push({ method, path, body: init.body ? JSON.parse(String(init.body)) : undefined });
        return ok({ meeting_decision: { id: 90 } });
      }
      if (path === "/decisions") return ok(REGISTER);
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function open(path = "/decisions") {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const subjects = () => screen.queryAllByTestId("decision-row").map((r) => r.querySelector("p")?.textContent);

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Decisions", () => {
  it("shows what holds, meeting by meeting, then searches without accents and filters", async () => {
    serve();
    const router = open();
    expect(await screen.findByRole("link", { name: "Conseil de décembre" })).toHaveAttribute("href", "/meetings/40");
    expect(subjects()).toEqual(["Marché de Noël relancé", "Le marché est annulé"]);

    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher une décision" }), { target: { value: "marche noel" } });
    await waitFor(() => expect(subjects()).toEqual(["Marché de Noël relancé"]));
    expect(router.state.location.search).toContain("q=marche");
    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher une décision" }), { target: { value: "zzz" } });
    fireEvent.click(await screen.findByRole("button", { name: "Effacer les filtres" }));
    await waitFor(() => expect(subjects()).toHaveLength(2));

    fireEvent.click(screen.getByRole("button", { name: "Remplacées" }));
    await waitFor(() => expect(subjects()).toEqual(["Trois immersions"]));
    expect(screen.getByText("par « Marché de Noël relancé »")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Modifier/ })).not.toBeInTheDocument();
  });

  it("a line of the minutes is recorded with who carries it and what replaced it", async () => {
    const calls = serve();
    open("/decisions?type=3");
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Le marché est annulé »" }));
    const panel = within(await screen.findByRole("dialog", { name: "Modifier la décision" }));
    fireEvent.click(panel.getByRole("combobox", { name: "Portée par" }));
    fireEvent.click(await panel.findByRole("option", { name: "Tom Exemple" }));
    fireEvent.click(panel.getByRole("combobox", { name: "Remplacée par" }));
    fireEvent.click(await panel.findByRole("option", { name: "Marché de Noël relancé · 18 décembre 2026" }));
    fireEvent.click(panel.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.queryByRole("dialog")).not.toBeInTheDocument());
    expect(calls).toEqual([
      {
        method: "POST",
        path: "/recordings/31/meeting_decisions",
        body: { subject: "Le marché est annulé", outcome: null, minutes_line: "Le marché est annulé", owner_id: 2, pole_id: null, superseded_by_id: 1 },
      },
    ]);
  });

  it("a line that is no decision leaves the register, and comes back with « Annuler »", async () => {
    const calls = serve();
    open();
    fireEvent.click(await screen.findByRole("button", { name: "Modifier « Marché de Noël relancé »" }));
    fireEvent.click(await screen.findByRole("button", { name: "Ce n'est pas une décision" }));
    fireEvent.click(await screen.findByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(calls.map((c) => [c.method, c.body])).toEqual([["PATCH", { dismissed: true }], ["PATCH", { dismissed: false }]]));
  });
});
