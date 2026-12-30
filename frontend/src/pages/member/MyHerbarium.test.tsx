import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, render, screen, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MyHerbarium, Stamp } from "../../api/memberHome";
import { waitFocus } from "../../test/waitFor";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import { probeRetry, stubRetainedFailure } from "../../test/followUpFailure";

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

const stamp = (key: string, title: string, extra: Partial<Stamp> = {}): Stamp => ({
  cle: key,
  pole: "academy",
  titre: title,
  date: "25 octobre",
  annee: 2026,
  plante: "pommier",
  inclinaison: 2,
  a_cueillir: false,
  lien: `/my/academy/${key}`,
  ...extra,
});

const HERBARIUM: MyHerbarium = {
  vide: false,
  compteurs: { cueillis: 3, depuis: 2025, a_cueillir: 1 },
  a_cueillir: [stamp("w", "Welcome Day", { a_cueillir: true, date: "à cueillir le 8 novembre" })],
  annees: [
    {
      annee: 2026,
      tampons: [stamp("t", "Taille des petits fruits"), stamp("m", "Chantier de Rhisnes", { pole: "heroes", lien: null, date: "15 octobre" })],
    },
    { annee: 2025, tampons: [stamp("g", "Greffer ses fruitiers", { annee: 2025, date: "15 mars" })] },
  ],
  activites: true,
};

function stub(answer: MyHerbarium | number) {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (typeof answer === "number")
        return Promise.resolve(new Response(JSON.stringify({ error: { code: answer === 403 ? "not_a_member" : "no_member" } }), { status: answer }));
      return Promise.resolve(new Response(JSON.stringify({ herbarium: structuredClone(answer) }), { status: 200 }));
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
    stub(HERBARIUM);
    renderPage();
    await waitFocus("heading", { level: 1, name: "Mon herbier" });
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

    const year = within(screen.getByTestId("herbier-annee-2026"));
    expect(year.getByText("2 tampons")).toBeTruthy();
    const [size, rhisnes] = year.getAllByTestId("herbier-tampon");
    expect(size!.getAttribute("href")).toBe("/my/academy/t");
    expect(size!.querySelector(".hb-stamp__year")?.textContent).toBe("2026");
    // Une mission archivée garde son tampon, sans lien.
    expect(rhisnes!.tagName).toBe("DIV");
    expect(rhisnes!.textContent).toContain("Food Forest Heroes :");
    expect(within(screen.getByTestId("herbier-annee-2025")).getByText("1 tampon")).toBeTruthy();
  });

  it("l'herbier vide propose les activités et les missions", async () => {
    stub({ vide: true, compteurs: { cueillis: 0, depuis: null, a_cueillir: 0 }, a_cueillir: [], annees: [], activites: false });
    renderPage();
    const empty = await screen.findByTestId("herbier-vide");
    expect(empty.textContent).toContain("Ton herbier attend son premier tampon");
    expect(within(empty).queryByRole("link", { name: "Voir mes activités" })).toBeNull();
    expect(within(empty).getByRole("link", { name: "Voir les missions" }).getAttribute("href")).toBe("/app/member/missions");
    expect(screen.queryByTestId("herbier-compteurs")).toBeNull();
    expect(screen.queryByRole("list", { name: "Les couleurs des tampons" })).toBeNull();
  });

  it("l'herbier vide d'un·e participant·e mène à ses activités", async () => {
    stub({ vide: true, compteurs: { cueillis: 0, depuis: null, a_cueillir: 0 }, a_cueillir: [], annees: [], activites: true });
    renderPage();
    const empty = await screen.findByTestId("herbier-vide");
    expect(within(empty).getByRole("link", { name: "Voir mes activités" }).getAttribute("href")).toBe("/member/activities");
  });

  it("réservé aux membres de l'association", async () => {
    stub(403);
    renderPage();
    expect((await screen.findByTestId("herbier-reserve")).textContent).toContain("L'herbier est réservé aux membres de l'association.");
  });

  it("un échec garde « Réessayer » monté pendant le nouvel essai, et le focus dessus", async () => {
    const { relacher } = stubRetainedFailure(ME);
    renderPage();
    await probeRetry({ alerte: "Impossible de charger ton herbier.", chargement: "Chargement de ton herbier…", relacher });
  });
});
