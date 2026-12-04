import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MonHerbier, Tampon } from "../../api/memberHome";
import { attendreFocus } from "../../test/attentes";
import { repondreSommaireVide } from "../../test/sommaireVide";
import { eprouverReessayer, stubEchecRetenu } from "../../test/echecRelance";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const tampon = (cle: string, titre: string, extra: Partial<Tampon> = {}): Tampon => ({
  cle,
  pole: "academy",
  titre,
  date: "25 octobre",
  annee: 2026,
  plante: "pommier",
  inclinaison: 2,
  a_cueillir: false,
  lien: `/my/academy/${cle}`,
  ...extra,
});

const HERBIER: MonHerbier = {
  vide: false,
  compteurs: { cueillis: 3, depuis: 2025, a_cueillir: 1 },
  a_cueillir: [tampon("w", "Welcome Day", { a_cueillir: true, date: "à cueillir le 8 novembre" })],
  annees: [
    {
      annee: 2026,
      tampons: [tampon("t", "Taille des petits fruits"), tampon("m", "Chantier de Rhisnes", { pole: "heroes", lien: null, date: "15 octobre" })],
    },
    { annee: 2025, tampons: [tampon("g", "Greffer ses fruitiers", { annee: 2025, date: "15 mars" })] },
  ],
  activites: true,
};

function stub(reponse: MonHerbier | number) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (typeof reponse === "number")
        return Promise.resolve(new Response(JSON.stringify({ error: { code: reponse === 403 ? "not_a_member" : "no_member" } }), { status: reponse }));
      return Promise.resolve(new Response(JSON.stringify({ herbarium: structuredClone(reponse) }), { status: 200 }));
    }),
  );
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/member/herbarium"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

describe("Mon herbier", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("l'en-tête et ses compteurs, la légende, ce qui reste à cueillir, puis les années ; le titre prend le focus", async () => {
    stub(HERBIER);
    renderPage();
    await attendreFocus("heading", { level: 1, name: "Mon herbier" });
    expect(screen.getByTestId("herbier-compteurs").textContent).toBe("3 tampons cueillisdepuis 20251 à cueillir");
    expect(
      within(screen.getByRole("list", { name: "Les couleurs des tampons" }))
        .getAllByRole("listitem")
        .map((li) => li.textContent),
    ).toEqual(["Semisto Academy", "Food Forest Heroes"]);
    expect(screen.getAllByRole("heading", { level: 2 }).map((h) => h.textContent)).toEqual(["À cueillir", "2026", "2025"]);

    const a = within(screen.getByTestId("herbier-section-a-cueillir"));
    expect(a.getByText("1 rendez-vous")).toBeTruthy();
    expect(a.getByTestId("herbier-a-cueillir").textContent).toBe("?Semisto Academy :Welcome Dayà cueillir le 8 novembre");

    const annee = within(screen.getByTestId("herbier-annee-2026"));
    expect(annee.getByText("2 tampons")).toBeTruthy();
    const [taille, rhisnes] = annee.getAllByTestId("herbier-tampon");
    expect(taille!.getAttribute("href")).toBe("/my/academy/t");
    expect(taille!.querySelector(".hb-stamp__year")?.textContent).toBe("2026");
    // Une mission archivée garde son tampon, sans lien.
    expect(rhisnes!.tagName).toBe("DIV");
    expect(rhisnes!.textContent).toContain("Food Forest Heroes :");
    expect(within(screen.getByTestId("herbier-annee-2025")).getByText("1 tampon")).toBeTruthy();
  });

  it("l'herbier vide propose les activités et les missions", async () => {
    stub({ vide: true, compteurs: { cueillis: 0, depuis: null, a_cueillir: 0 }, a_cueillir: [], annees: [], activites: false });
    renderPage();
    const vide = await screen.findByTestId("herbier-vide");
    expect(vide.textContent).toContain("Ton herbier attend son premier tampon");
    expect(within(vide).queryByRole("link", { name: "Voir mes activités" })).toBeNull();
    expect(within(vide).getByRole("link", { name: "Voir les missions" }).getAttribute("href")).toBe("/app/member/missions");
    expect(screen.queryByTestId("herbier-compteurs")).toBeNull();
    expect(screen.queryByRole("list", { name: "Les couleurs des tampons" })).toBeNull();
  });

  it("l'herbier vide d'un·e participant·e mène à ses activités", async () => {
    stub({ vide: true, compteurs: { cueillis: 0, depuis: null, a_cueillir: 0 }, a_cueillir: [], annees: [], activites: true });
    renderPage();
    const vide = await screen.findByTestId("herbier-vide");
    expect(within(vide).getByRole("link", { name: "Voir mes activités" }).getAttribute("href")).toBe("/member/activities");
  });

  it("réservé aux membres de l'association", async () => {
    stub(403);
    renderPage();
    expect((await screen.findByTestId("herbier-reserve")).textContent).toContain("L'herbier est réservé aux membres de l'association.");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubEchecRetenu(ME);
    renderPage();
    await eprouverReessayer({ alerte: "Impossible de charger ton herbier.", chargement: "Chargement de ton herbier…", relacher });
  });
});
