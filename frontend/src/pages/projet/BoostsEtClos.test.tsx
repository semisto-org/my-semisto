import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { MemoryRouter } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { Commentaires, type Cible } from "./FilDuRecording";

// Close and reopen comments: spine gestures shared by project item pages.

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
