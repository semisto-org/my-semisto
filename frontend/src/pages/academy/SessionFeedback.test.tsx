import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { SessionFeedback } from "../../api/academySessionFeedback";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tab = (key: string, label: string, url: string) => ({ key: key, label: label, url, account: null, balance_cents: null });
const notes = [1, 2, 3, 4, 5].map((n) => ({ value: n, label: `${n} / 5` }));

const WITH: SessionFeedback = {
  id: 4,
  header: {
    session: {
      project_id: 11, name: "Concevoir sa forêt comestible", track: { key: "open", label: "Inscriptions ouvertes" }, type: null,
      from: "2027-01-09", until: "2027-01-10", location: "Les 4 Sources", facilitators: [], canceled: false, day_of: null,
    },
    tabs: [tab("inscrits", "Inscrit·es", "/app/academy/sessions/4"), tab("feedbacks", "Retours", "/app/academy/sessions/4/feedback")],
    settings: "/app/academy/sessions/4/settings",
  },
  can_write: true,
  notes,
  class_sessions: [
    {
      id: 31, label: "Week-end 1 · 9 janv. 2027", count_label: "1 retour",
      feedbacks: [{ id: 81, rating: 4, rating_label: "4 / 5", recommend: true, recommend_label: "Recommande", comment: "Très clair.", date_label: "10 janv. 2027" }],
    },
    { id: 32, label: "Week-end 2 · 6 févr. 2027", count_label: "Aucun retour", feedbacks: [] },
  ],
};

type Call = { url: string; method: string; body: unknown };

function stub({ data = WITH, refusal: refusal }: { data?: SessionFeedback; refusal?: { status: number; code: string; field?: string } } = {}) {
  const calls: Call[] = [];
  const state = structuredClone(data);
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
        if (refusal) return ok({ error: { code: refusal.code, ...(refusal.field ? { field: refusal.field } : {}) } }, refusal.status);
        const s = state.class_sessions.find((x) => x.id === body.class_session_id)!;
        s.feedbacks.unshift({ id: 90 + calls.length, rating: body.rating, rating_label: `${body.rating} / 5`, recommend: body.would_recommend, recommend_label: null, comment: body.comment || null, date_label: "3 déc. 2026" });
        s.count_label = `${s.feedbacks.length} retour${s.feedbacks.length > 1 ? "s" : ""}`;
        return ok({ return_to: { id: 90 + calls.length } }, 201);
      }
      if (path === "/my/academy/sessions/4/feedbacks") return ok({ academy_session_feedbacks: state });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
  return { calls };
}

function renderPage(entry = "/academy/sessions/4/feedback") {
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

describe("Academy, les retours de séance d'une session", () => {
  it("groups the feedbacks by seance, stars read as a note, the tab is current", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { name: "Retours de séance", level: 2 })).toBeInTheDocument();
    const a = screen.getByRole("region", { name: "Week-end 1 · 9 janv. 2027" });
    expect(within(a).getByRole("img", { name: "Note : 4 / 5" })).toBeInTheDocument();
    expect(within(a).getByText("Recommande")).toBeInTheDocument();
    expect(within(a).getByText("Très clair.")).toBeInTheDocument();
    expect(within(screen.getByRole("region", { name: "Week-end 2 · 6 févr. 2027" })).getByText("Pas encore de retour pour cette séance.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Retours" })).toHaveAttribute("aria-current", "page");
  });

  it("notes a seance: no note is refused on the field, then it is saved and announced", async () => {
    const { calls } = stub();
    renderPage();
    const form = within(await screen.findByTestId("feedback-form"));
    fireEvent.click(form.getByRole("button", { name: "Enregistrer le retour" }));
    const note = form.getByRole("combobox", { name: "Note" });
    expect(await form.findByRole("alert")).toHaveTextContent("Choisis une note de 1 à 5.");
    await waitFor(() => expect(note).toHaveFocus());
    expect(note).toHaveAttribute("aria-invalid", "true");
    expect(note.getAttribute("aria-describedby")).toBe(form.getByRole("alert").id);
    expect(calls).toEqual([]);

    fireEvent.change(form.getByRole("combobox", { name: "Séance" }), { target: { value: "32" } });
    fireEvent.change(note, { target: { value: "5" } });
    fireEvent.click(form.getByRole("checkbox", { name: "Recommanderait la formation" }));
    fireEvent.change(form.getByRole("textbox", { name: "Commentaire" }), { target: { value: "  Belle journée. " } });
    fireEvent.click(form.getByRole("button", { name: "Enregistrer le retour" }));

    await waitFor(() => expect(screen.getByTestId("retours-annonce")).toHaveTextContent("Retour enregistré pour Week-end 2 · 6 févr. 2027."));
    expect(calls).toEqual([{ url: "/my/academy/sessions/4/feedbacks", method: "POST", body: { class_session_id: 32, rating: 5, comment: "Belle journée.", would_recommend: true } }]);
    const two = screen.getByRole("region", { name: "Week-end 2 · 6 févr. 2027" });
    expect(await within(two).findByRole("img", { name: "Note : 5 / 5" })).toBeInTheDocument();
    expect(form.queryByRole("alert")).not.toBeInTheDocument();
    expect(form.getByRole("combobox", { name: "Note" })).toHaveValue("");
    expect(form.getByRole("combobox", { name: "Note" })).not.toHaveAttribute("aria-invalid");
  });

  it("a refusal for a reader: an alert that takes the focus", async () => {
    stub({ refusal: { status: 403, code: "read_only_project" } });
    renderPage();
    const form = within(await screen.findByTestId("feedback-form"));
    fireEvent.change(form.getByRole("combobox", { name: "Note" }), { target: { value: "3" } });
    fireEvent.click(form.getByRole("button", { name: "Enregistrer le retour" }));
    await waitFor(() => expect(form.getByRole("alert")).toHaveTextContent("Tu ne fais que lire cette session"));
    await waitFor(() => expect(form.getByRole("alert")).toHaveFocus());
  });

  it("who only reads gets the feedbacks without the form; no seance, the empty text", async () => {
    stub({ data: { ...WITH, can_write: false } });
    renderPage();
    expect(await screen.findByText("Très clair.")).toBeInTheDocument();
    expect(screen.queryByTestId("feedback-form")).not.toBeInTheDocument();
    cleanup();
    vi.unstubAllGlobals();

    stub({ data: { ...WITH, can_write: false, class_sessions: [] } });
    renderPage();
    expect(await screen.findByText("Planifie au moins une séance pour recueillir des retours.")).toBeInTheDocument();
  });
});
