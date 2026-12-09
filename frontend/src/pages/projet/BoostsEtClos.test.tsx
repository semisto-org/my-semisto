import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { MemoryRouter } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { Boosts, Commentaires, type Cible } from "./FilDuRecording";

// Booster, retirer SON boost, clore et rouvrir les commentaires : les gestes de
// la spine partagés par les pages d'élément d'un projet.

const JULIE = { id: 2, name: "Julie Exemple" };
const LEA = { id: 1, name: "Léa Martin" };

const cible = (sur: Partial<Cible> = {}): Cible => ({
  commentaires: [],
  commentaires_clos: false,
  boosts: [
    { id: 5, content: "👏", auteur: JULIE, mine: false },
    { id: 6, content: "🙌", auteur: LEA, mine: true },
  ],
  abonnes: [],
  abonne: false,
  projet: { hub_id: 3, writable: true },
  recordingId: 101,
  cles: [["page", 101]],
  genre: "carte",
  ...sur,
});

type Appel = { url: string; method: string; body?: Record<string, unknown>; hub?: string };

function stub(refus?: { status: number; code: string }) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method: init.method ?? "GET", body: init.body ? JSON.parse(init.body as string) : undefined, hub: headers["X-Hub-Id"] });
      if (refus) return Promise.resolve(new Response(JSON.stringify({ error: { code: refus.code } }), { status: refus.status }));
      return Promise.resolve(new Response(JSON.stringify({}), { status: 200 }));
    }),
  );
  return appels;
}

function rendre(c: Cible, annoncer = vi.fn()) {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter>
        <Boosts boosts={c.boosts} cible={c} annoncer={annoncer} />
        <Commentaires cible={c} annoncer={annoncer} texte="" setTexte={() => {}} />
      </MemoryRouter>
    </QueryClientProvider>,
  );
  return annoncer;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Booster", () => {
  it("un emoji rapide pose le boost dans le hub du projet et l'annonce", async () => {
    const appels = stub();
    const annoncer = rendre(cible());
    fireEvent.click(screen.getByRole("button", { name: /Booster/ }));
    fireEvent.click(await screen.findByRole("button", { name: "Booster avec 🎉" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/101/boost"))).toMatchObject({ method: "POST", body: { content: "🎉" }, hub: "3" }));
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Ton boost 🎉 est posé."));
    // Le composeur se referme et le focus revient à « Booster ».
    await waitFor(() => expect(screen.getByRole("button", { name: /Booster/ })).toHaveFocus());
  });

  it("un mot court : 16 caractères au plus, un champ vide est refusé sur le champ", async () => {
    const appels = stub();
    rendre(cible());
    fireEvent.click(screen.getByRole("button", { name: /Booster/ }));
    const champ = await screen.findByLabelText("Ou écris un boost court");
    expect(champ).toHaveAttribute("maxlength", "16");
    const groupe = screen.getByRole("group", { name: "Booster cette carte" });
    fireEvent.click(within(groupe).getByRole("button", { name: "Booster" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris ton boost, ou choisis un emoji.");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveFocus();
    expect(appels.filter((a) => a.method === "POST")).toHaveLength(0);
    fireEvent.change(champ, { target: { value: "Bravo !" } });
    fireEvent.click(within(groupe).getByRole("button", { name: "Booster" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/boost"))?.body).toEqual({ content: "Bravo !" }));
  });

  it("on ne retire que SON boost, par son identifiant", async () => {
    const appels = stub();
    const annoncer = rendre(cible());
    expect(screen.getAllByRole("button", { name: /Retirer ton boost/ })).toHaveLength(1);
    fireEvent.click(screen.getByRole("button", { name: "Retirer ton boost 🙌" }));
    await waitFor(() => expect(appels.find((a) => a.method === "DELETE")).toMatchObject({ url: expect.stringContaining("/recordings/101/boost"), body: { boost_id: 6 }, hub: "3" }));
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Ton boost 🙌 est retiré."));
  });

  it("un projet en lecture seule : les boosts se lisent, sans geste", () => {
    rendre(cible({ projet: { hub_id: 3, writable: false } }));
    expect(screen.getByRole("list", { name: "Boosts" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Booster/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /Retirer ton boost/ })).toBeNull();
    expect(screen.queryByRole("button", { name: /commentaires/ })).toBeNull();
  });

  it("un refus du serveur se dit, sans fermer le composeur", async () => {
    stub({ status: 403, code: "read_only_project" });
    rendre(cible());
    fireEvent.click(screen.getByRole("button", { name: /Booster/ }));
    fireEvent.click(await screen.findByRole("button", { name: "Booster avec 👍" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Tu lis ce projet sans pouvoir y écrire.");
    expect(screen.getByRole("group", { name: "Booster cette carte" })).toBeInTheDocument();
  });
});

describe("Clore et rouvrir les commentaires", () => {
  it("clore : le geste part dans le hub du projet et l'annonce se fait", async () => {
    const appels = stub();
    const annoncer = rendre(cible());
    fireEvent.click(screen.getByRole("button", { name: "Clore les commentaires" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/recordings/101/close_comments"))).toMatchObject({ method: "POST", hub: "3" }));
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Commentaires clos : plus personne ne peut commenter."));
  });

  it("rouvrir : un fil clos propose de le rouvrir et ne montre pas le formulaire", async () => {
    const appels = stub();
    const annoncer = rendre(cible({ commentaires_clos: true }));
    expect(screen.getByText("Les commentaires sont clos.")).toBeInTheDocument();
    expect(screen.queryByLabelText("Ajouter un commentaire")).toBeNull();
    fireEvent.click(screen.getByRole("button", { name: "Rouvrir les commentaires" }));
    await waitFor(() => expect(appels.find((a) => a.url.endsWith("/reopen_comments"))).toMatchObject({ method: "POST", hub: "3" }));
    await waitFor(() => expect(annoncer).toHaveBeenCalledWith("Commentaires rouverts."));
  });

  it("un refus se dit en alerte", async () => {
    stub({ status: 500, code: "boom" });
    rendre(cible());
    fireEvent.click(screen.getByRole("button", { name: "Clore les commentaires" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Les commentaires n'ont pas pu être clos.");
  });
});
