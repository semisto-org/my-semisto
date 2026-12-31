import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import type { ProgramItem, SessionProgram } from "../../api/academyProgram";
import { makeQueryClient, routes } from "../../app/App";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants: [],
  },
};

const moment = (id: number, day: string, title: string, rest: Partial<ProgramItem> = {}): ProgramItem => ({
  id, day, title, starts: null, ends: null, details_html: null, details_source: "", facilitator_ids: [], facilitators: [], ...rest,
});
const classSession = { id: 9, title: "Semaine Focus", url: "/app/academy/sessions/4/classes/9", day_program_html: null };
const PROGRAM: SessionProgram = {
  id: 4,
  project_id: 11,
  header: {
    session: { project_id: 11, name: "Focus sur mon jardin-forêt", track: { key: "open", label: "Inscriptions ouvertes" }, type: null, from: "2027-03-15", until: "2027-03-16", location: null, facilitators: [], canceled: false, day_of: null },
    tabs: [{ key: "program", label: "Déroulement", url: "/app/academy/sessions/4/program", account: null, balance_cents: null }],
    settings: null,
  },
  writable: true,
  shared: false,
  overview_url: "/app/academy/sessions/4/overview",
  days: [
    { date: "2027-03-01", in_session: false, class_sessions: [], items: [moment(3, "2027-03-01", "Ancienne date")] },
    { date: "2027-03-15", in_session: true, class_sessions: [{ ...classSession, day_program_html: "<p>Bottes utiles</p>" }], items: [moment(1, "2027-03-15", "Accueil", { starts: "08:30", ends: "10:00", facilitator_ids: [7], facilitators: ["Ada Exemple"] })] },
    { date: "2027-03-16", in_session: true, class_sessions: [classSession], items: [] },
  ],
  facilitator_candidates: [{ id: 7, name: "Ada Exemple" }],
};

function open(program: SessionProgram = PROGRAM, answer: [unknown, number] = [{ program_item: {} }, 201]) {
  const writes: { url: string; method: string; body: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const ok = (json: unknown) => Promise.resolve(new Response(JSON.stringify(json), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      const empty = answerEmptyTableOfContents(url);
      if (empty) return empty;
      if (init?.method && init.method !== "GET") {
        writes.push({ url: url.replace("/api/v1", ""), method: init.method, body: init.body ? JSON.parse(String(init.body)) : null });
        return Promise.resolve(new Response(answer[1] === 204 ? null : JSON.stringify(answer[0]), { status: answer[1] }));
      }
      return url.endsWith("/my/academy/sessions/4/program") ? ok({ academy_session_program: program }) : ok({});
    }),
  );
  const router = createMemoryRouter(routes, { initialEntries: ["/academy/sessions/4/program"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return writes;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("the Déroulement tab", () => {
  it("shows each day of the session, its moments and the text written in the séance", async () => {
    open();
    const [stray, first, second] = await screen.findAllByTestId("program-day");
    expect(stray).toHaveTextContent("Hors des datesLundi 1er mars");
    expect(first).toHaveTextContent("Jour 1Lundi 15 mars");
    expect(first).toHaveTextContent("8h30 à 10hAccueilavec Ada Exemple");
    expect(within(first!).getByTestId("program-seance-text")).toHaveTextContent("Bottes utiles");
    expect(second).toHaveTextContent("Rien de prévu pour l'instant.");
  });

  it("adds moments one after the other: the next starts where the last one ends", async () => {
    const writes = open();
    fireEvent.click(await screen.findByRole("button", { name: "Ajouter un moment, lundi 15 mars" }));
    const form = () => screen.getByTestId("program-item-form");
    expect(within(form()).getByLabelText("De")).toHaveValue("10:00");
    fireEvent.change(within(form()).getByLabelText("À"), { target: { value: "09:00" } });
    fireEvent.click(within(form()).getByRole("button", { name: "Ajouter" }));
    expect(within(form()).getByText("Indique ce qui se passe.")).toBeInTheDocument();
    expect(within(form()).getByText("La fin doit venir après le début.")).toBeInTheDocument();
    expect(writes).toHaveLength(0);
    fireEvent.change(within(form()).getByLabelText("Que se passe-t-il ?"), { target: { value: "Visite" } });
    fireEvent.change(within(form()).getByLabelText("À"), { target: { value: "12:00" } });
    fireEvent.click(within(form()).getByRole("button", { name: "Ajouter et continuer" }));
    await waitFor(() => expect(within(form()).getByLabelText("De")).toHaveValue("12:00"));
    expect(within(form()).getByLabelText("Que se passe-t-il ?")).toHaveValue("");
    expect(writes).toEqual([{ url: "/projects/11/program_items", method: "POST", body: { day: "2027-03-15", starts: "10:00", ends: "12:00", title: "Visite", details: "", facilitator_ids: [] } }]);
  });

  it("corrects, then removes a moment after a confirmation", async () => {
    const writes = open(PROGRAM, [null, 204]);
    fireEvent.click(await screen.findByRole("button", { name: "Modifier Accueil" }));
    const form = screen.getByTestId("program-item-form");
    expect(within(form).getByRole("button", { name: "Retirer Ada Exemple" })).toBeInTheDocument();
    fireEvent.click(within(form).getByRole("button", { name: "Supprimer" }));
    expect(writes).toHaveLength(0);
    fireEvent.click(within(within(form).getByRole("group", { name: "Supprimer" })).getByRole("button", { name: "Supprimer" }));
    await waitFor(() => expect(writes).toEqual([{ url: "/projects/11/program_items/1", method: "DELETE", body: null }]));
  });

  it("shows it to participants", async () => {
    const writes = open(PROGRAM, [{ program: { shared: true } }, 200]);
    fireEvent.click(await screen.findByRole("switch", { name: "Montrer aux participant·es" }));
    await waitFor(() => expect(writes).toEqual([{ url: "/projects/11/program", method: "PATCH", body: { shared: true } }]));
  });

  it("moves a day left outside the dates", async () => {
    const writes = open(PROGRAM, [{ moved: 1 }, 200]);
    fireEvent.click(await screen.findByRole("combobox", { name: "Déplacer tout le lundi 1er mars vers" }));
    fireEvent.click(screen.getByRole("option", { name: "Mardi 16 mars" }));
    await waitFor(() => expect(writes).toEqual([{ url: "/projects/11/program/move_day", method: "POST", body: { from: "2027-03-01", to: "2027-03-16" } }]));
  });

  it("only reads for someone who cannot write; says where to add dates when there are none", async () => {
    open({ ...PROGRAM, writable: false });
    await screen.findAllByTestId("program-day");
    expect(screen.queryByRole("button", { name: /Ajouter/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Modifier Accueil" })).not.toBeInTheDocument();
    expect(screen.queryByRole("switch")).not.toBeInTheDocument();
    cleanup();
    open({ ...PROGRAM, days: [] });
    expect(await screen.findByTestId("program-empty")).toHaveTextContent("Ajoute ses séances dans l'Aperçu");
  });
});
