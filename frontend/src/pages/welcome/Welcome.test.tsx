import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { waitFocus } from "../../test/waitFor";
import { stubSemos } from "../../test/semosStub";

// Une visite fictive.
const VISIT = {
  person: { id: 7, name: "Léa Exemple", first_name: "Léa" },
  projects: [
    { id: 1, name: "Jardin des Fraises", pole: { label: "Academy", color: "#b01a19" } },
    { id: 2, name: "Atelier sans pôle", pole: null },
  ],
  nova: { name: "Nova", projects_count: 2, skills: ["Reconnaître un noyer"] },
  tools: { project: { id: 1, name: "Jardin des Fraises" }, items: [{ id: 3, kind: "todoset", name: "Tâches du verger" }] },
  meeting_types: [{ id: 4, name: "Semisto Day" }],
};

function renderPage(entry = "/welcome") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const stubVisit = (visit: unknown = VISIT) =>
  stubSemos((url) => (url.endsWith("/my/welcome") ? { status: 200, body: { my_welcome: visit } } : undefined));

describe("La visite d'accueil", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("montre SES projets, avec le pôle ou « Sans pôle », et le titre prend le focus", async () => {
    stubVisit();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Tes équipes et activités, Léa" });
    expect(screen.getByText("Jardin des Fraises")).toBeInTheDocument();
    expect(screen.getByText("Academy")).toBeInTheDocument();
    expect(screen.getByText("Sans pôle")).toBeInTheDocument();
    expect(screen.getByTestId("bienvenue-etape")).toHaveTextContent("Étape 3 sur 6 · Tes équipes et activités");
  });

  it("sans projet, l'écran le dit et la visite continue", async () => {
    stubVisit({ ...VISIT, projects: [], tools: { project: null, items: [] } });
    renderPage();
    await waitFocus("heading", { level: 1, name: "Tes équipes et activités, Léa" });
    expect(screen.getByTestId("bienvenue-projets-vide")).toBeInTheDocument();
    expect(screen.getByTestId("bienvenue-suivant")).toBeInTheDocument();
  });

  it("les trois découvertes se suivent, nourries du hub, puis « C'est parti ! » mène à la fête", async () => {
    stubVisit();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Tes équipes et activités, Léa" });
    // Le focus est sur « Suivant » avant le clic : il doit passer au titre suivant.
    screen.getByTestId("bienvenue-suivant").focus();
    fireEvent.click(screen.getByTestId("bienvenue-suivant"));
    await waitFocus("heading", { level: 1, name: "Nova, ta coéquipière" });
    expect(screen.getByText("Reconnaître un noyer")).toBeInTheDocument();
    fireEvent.click(screen.getByTestId("bienvenue-suivant"));
    await waitFocus("heading", { level: 1, name: "Les outils d'une équipe" });
    expect(screen.getByText("Tâches du verger")).toBeInTheDocument();
    fireEvent.click(screen.getByTestId("bienvenue-suivant"));
    await waitFocus("heading", { level: 1, name: "Le facilitateur de réunion" });
    expect(screen.getByText("Semisto Day")).toBeInTheDocument();

    fireEvent.click(screen.getByTestId("bienvenue-finir"));
    expect(await screen.findByRole("dialog", { name: "Bienvenue !" })).toBeInTheDocument();
    fireEvent.click(screen.getByTestId("bienvenue-fete-fermer"));
    expect(screen.queryByRole("dialog")).toBeNull();
  });

  it("la pastille de pôle prend la couleur du pôle et son fond doux", async () => {
    stubVisit();
    renderPage();
    await waitFocus("heading", { level: 1, name: "Tes équipes et activités, Léa" });
    const badge = screen.getByText("Academy");
    expect(badge).toHaveStyle({ color: "rgb(176, 26, 25)", background: "rgba(176,26,25,0.12)" });
  });

  it("« Passer » arrive au même endroit, dès le premier écran", async () => {
    stubSemos((url) => {
      if (url.endsWith("/my/welcome")) return { status: 200, body: { my_welcome: VISIT } };
      return undefined;
    });
    const router = renderPage();
    await waitFocus("heading", { level: 1, name: "Tes équipes et activités, Léa" });
    fireEvent.click(screen.getByTestId("bienvenue-passer"));
    expect(router.state.location.pathname).toBe("/");
    expect(router.state.location.state).toEqual({ celebration: true });
  });

  it("un écran de la visite qui n'existe pas revient au premier", async () => {
    stubVisit();
    const router = renderPage("/welcome/licorne");
    await waitFocus("heading", { level: 1, name: "Tes équipes et activités, Léa" });
    expect(router.state.location.pathname).toBe("/welcome");
  });

  it("éteint (404), la visite n'existe pas : retour à l'accueil", async () => {
    stubSemos((url) => (url.endsWith("/my/welcome") ? { status: 404, body: { error: { code: "not_found" } } } : undefined));
    const router = renderPage();
    await vi.waitFor(() => expect(router.state.location.pathname).toBe("/"));
  });
});
