import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ReponsesSession } from "../../api/academySessionReponses";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const onglet = (cle: string, libelle: string, url: string) => ({ cle, libelle, url, compte: null, solde_cents: null });

const AVEC: ReponsesSession = {
  id: 4,
  entete: {
    session: {
      projet_id: 11, nom: "Concevoir sa forêt comestible", parcours: { cle: "open", libelle: "Inscriptions ouvertes" }, type: null,
      du: "2027-01-09", au: "2027-01-10", lieu: "Les 4 Sources", animateurs: [], annulee: false, jour_j: null,
    },
    onglets: [onglet("inscrits", "Inscrit·es", "/app/academy/sessions/4"), onglet("answers", "Réponses", "/app/academy/sessions/4/reponses")],
    reglages: "/app/academy/sessions/4/reglages",
  },
  question: "Quel est ton profil professionnel ?",
  referral_question: "Comment as-tu connu cette formation ?",
  modifier_question: "/app/academy/types/7",
  export_url: "/participant_lists/4/answers.csv",
  reponses: [
    { id: 51, nom: "Nina Exemple", fiche: "/app/academy/sessions/4/registrations/51", date_label: "2 décembre 2026", reponse: "Maraîchère.", question_posee: null, referral: ["Newsletter Semisto", "Autre : Foire de Libramont"] },
    { id: 52, nom: "Tom Exemple", fiche: "/app/academy/sessions/4/registrations/52", date_label: "3 décembre 2026", reponse: null, question_posee: "Ton terrain ?", referral: null },
  ],
};

function stub(donnees: ReponsesSession) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.replace(/^\/api\/v1/, "") === "/my/academy/sessions/4/answers") return ok({ academy_session_answers: donnees });
      return ok({ error: { code: "not_found" } }, 404);
    }),
  );
}

function renderPage(entree = "/academy/sessions/4/reponses") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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
    stub(AVEC);
    renderPage();
    expect(await screen.findByRole("heading", { name: "Réponses au formulaire", level: 2 })).toBeInTheDocument();
    expect(screen.getByTestId("answers-question")).toHaveTextContent("« Quel est ton profil professionnel ? »");
    expect(screen.getByRole("link", { name: "Modifier la question" })).toHaveAttribute("href", "/academy/types/7");
    const export_ = screen.getByRole("link", { name: "Exporter (CSV)" });
    expect(export_).toHaveAttribute("href", "/participant_lists/4/answers.csv");
    expect(export_).toHaveAttribute("download");
    const lignes = screen.getAllByTestId("answer-row");
    const nina = lignes[0]!;
    const tom = lignes[1]!;
    expect(within(nina).getByRole("link", { name: "Nina Exemple" })).toHaveAttribute("href", "/academy/sessions/4/registrations/51");
    expect(nina).toHaveTextContent("Maraîchère.");
    expect(within(nina).getByTestId("answer-referral")).toHaveTextContent("Comment as-tu connu cette formation ?Newsletter SemistoAutre : Foire de Libramont");
    expect(within(tom).queryByTestId("answer-referral")).not.toBeInTheDocument();
    expect(tom).toHaveTextContent("Pas de réponse");
    expect(tom).toHaveTextContent("Question posée : « Ton terrain ? »");
    expect(screen.getByRole("link", { name: "Réponses" })).toHaveAttribute("aria-current", "page");
  });

  it("no free question: only the channels, and « Pas de réponse » when they were left blank", async () => {
    stub({ ...AVEC, question: null, reponses: [{ ...AVEC.reponses[0]!, reponse: null, referral: [] }] });
    renderPage();
    const ligne = await screen.findByTestId("answer-row");
    expect(within(ligne).getAllByText("Pas de réponse")).toHaveLength(1);
    expect(within(ligne).getByTestId("answer-referral")).toHaveTextContent("Pas de réponse");
  });

  it("no question and nobody: says where the question is set, without the edit link", async () => {
    stub({ ...AVEC, question: null, modifier_question: null, reponses: [] });
    renderPage();
    expect(await screen.findByText(/Aucune question libre n'est posée pour cette activité/)).toBeInTheDocument();
    expect(screen.getByText("Personne n'a encore répondu.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Modifier la question" })).not.toBeInTheDocument();
  });
});
