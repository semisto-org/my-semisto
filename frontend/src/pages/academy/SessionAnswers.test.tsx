import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { SessionAnswers } from "../../api/academySessionAnswers";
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

const WITH: SessionAnswers = {
  id: 4,
  header: {
    session: {
      project_id: 11, name: "Concevoir sa forêt comestible", track: { key: "open", label: "Inscriptions ouvertes" }, type: null,
      from: "2027-01-09", until: "2027-01-10", location: "Les 4 Sources", facilitators: [], canceled: false, day_of: null,
    },
    tabs: [tab("inscrits", "Inscrit·es", "/app/academy/sessions/4"), tab("answers", "Réponses", "/app/academy/sessions/4/answers")],
    settings: "/app/academy/sessions/4/settings",
  },
  question: "Quel est ton profil professionnel ?",
  referral_question: "Comment as-tu connu cette formation ?",
  edit_question: "/app/academy/types/7",
  export_url: "/participant_lists/4/answers.csv",
  replies: [
    { id: 51, name: "Nina Exemple", record_sheet: "/app/academy/sessions/4/registrations/51", date_label: "2 décembre 2026", reply: "Maraîchère.", question_asked: null, referral: ["Newsletter Semisto", "Autre : Foire de Libramont"] },
    { id: 52, name: "Tom Exemple", record_sheet: "/app/academy/sessions/4/registrations/52", date_label: "3 décembre 2026", reply: null, question_asked: "Ton terrain ?", referral: null },
  ],
};

function stub(data: SessionAnswers) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.replace(/^\/api\/v1/, "") === "/my/academy/sessions/4/answers") return ok({ academy_session_answers: data });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
}

function renderPage(entry = "/academy/sessions/4/answers") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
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

describe("Academy, les réponses à la question d'une session", () => {
  it("reads the question, each answer with its registration, and exports the CSV from v1", async () => {
    stub(WITH);
    renderPage();
    expect(await screen.findByRole("heading", { name: "Réponses au formulaire", level: 2 })).toBeInTheDocument();
    expect(screen.getByTestId("answers-question")).toHaveTextContent("« Quel est ton profil professionnel ? »");
    expect(screen.getByRole("link", { name: "Modifier la question" })).toHaveAttribute("href", "/academy/types/7");
    const export_ = screen.getByRole("link", { name: "Exporter (CSV)" });
    expect(export_).toHaveAttribute("href", "/participant_lists/4/answers.csv");
    expect(export_).toHaveAttribute("download");
    const rows = screen.getAllByTestId("answer-row");
    const nina = rows[0]!;
    const tom = rows[1]!;
    expect(within(nina).getByRole("link", { name: "Nina Exemple" })).toHaveAttribute("href", "/academy/sessions/4/registrations/51");
    expect(nina).toHaveTextContent("Maraîchère.");
    expect(within(nina).getByTestId("answer-referral")).toHaveTextContent("Comment as-tu connu cette formation ?Newsletter SemistoAutre : Foire de Libramont");
    expect(within(tom).queryByTestId("answer-referral")).not.toBeInTheDocument();
    expect(tom).toHaveTextContent("Pas de réponse");
    expect(tom).toHaveTextContent("Question posée : « Ton terrain ? »");
    expect(screen.getByRole("link", { name: "Réponses" })).toHaveAttribute("aria-current", "page");
  });

  it("no free question: only the channels, and « Pas de réponse » when they were left blank", async () => {
    stub({ ...WITH, question: null, replies: [{ ...WITH.replies[0]!, reply: null, referral: [] }] });
    renderPage();
    const row = await screen.findByTestId("answer-row");
    expect(within(row).getAllByText("Pas de réponse")).toHaveLength(1);
    expect(within(row).getByTestId("answer-referral")).toHaveTextContent("Pas de réponse");
  });

  it("no question and nobody: says where the question is set, without the edit link", async () => {
    stub({ ...WITH, question: null, edit_question: null, replies: [] });
    renderPage();
    expect(await screen.findByText(/Aucune question libre n'est posée pour cette activité/)).toBeInTheDocument();
    expect(screen.getByText("Personne n'a encore répondu.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier la question" })).not.toBeInTheDocument();
  });
});
