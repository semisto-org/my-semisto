import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient } from "../../app/App";
import type { ParcoursInscription } from "../../api/academySession";
import { SessionFunnel, nomSource } from "./SessionFunnel";

const BASE: ParcoursInscription = {
  configured: true,
  since: "2026-11-01",
  form_tracked_since: "2026-12-17",
  registrations: { total: 6, online: 5 },
  page: { url: "https://www.semisto.org/fr/formations/focus-jardin-foret", paths: ["/fr/formations/focus-jardin-foret"], found_by: "link", visitors: 400 },
  form: { visitors: 50 },
  sources: [
    { name: "Google", visitors: 30, registrations: 3 },
    { name: "Direct / None", visitors: 20, registrations: 0 },
  ],
  error: null,
};

function monter(corps: ParcoursInscription) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      return Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <SessionFunnel id="4" />
    </QueryClientProvider>,
  );
  return appels;
}

describe("Parcours d'inscription d'une session", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("montre les trois étapes, les taux et les sources", async () => {
    const appels = monter(BASE);
    const etapes = await screen.findByTestId("parcours-etapes");
    expect(appels[0]).toMatch(/\/my\/academy\/sessions\/4\/funnel$/);
    const [page, form, inscrits] = within(etapes).getAllByRole("listitem");
    expect(page).toHaveTextContent("400 visiteurs");
    expect(within(page!).getByRole("link")).toHaveAttribute("href", BASE.page!.url);
    expect(form).toHaveTextContent("13 % des visiteurs de la page");
    expect(inscrits).toHaveTextContent("6 personnes");
    expect(inscrits).toHaveTextContent("Dont 5 en ligne, soit 10 % des visiteurs du formulaire");
    const sources = screen.getByTestId("parcours-sources");
    expect(sources).toHaveTextContent("Google");
    expect(sources).toHaveTextContent("3 inscriptions");
    expect(sources).toHaveTextContent("Accès direct");
    expect(screen.getByTestId("parcours-inscription")).toHaveTextContent("Le formulaire est suivi depuis le 17 décembre 2026");
  });

  it("sans clé Plausible : les inscriptions seules, et ce qu'il manque", async () => {
    monter({ ...BASE, configured: false, page: null, form: null, sources: [] });
    expect(await screen.findByText(/il manque la clé de l'API Plausible/)).toBeInTheDocument();
    expect(screen.queryByTestId("parcours-sources")).not.toBeInTheDocument();
    expect(screen.getAllByRole("listitem")[2]).toHaveTextContent("6 personnes");
  });

  it("une page introuvable le dit, Plausible muet aussi", async () => {
    monter({ ...BASE, page: null });
    expect(await screen.findByText(/Aucune page du site ne renvoie vers ce formulaire/)).toBeInTheDocument();
    cleanup();
    monter({ ...BASE, error: "unavailable", page: null, form: null, sources: [] });
    expect(await screen.findByText(/Plausible ne répond pas/)).toBeInTheDocument();
  });

  it("nomme les sources en français", () => {
    expect(nomSource("Direct / None")).toMatch(/Accès direct/);
    expect(nomSource("Facebook")).toBe("Facebook");
    expect(nomSource("substack")).toBe("Newsletter (Substack)");
    expect(nomSource("checkout.stripe.com")).toMatch(/Retour du paiement/);
  });
});
