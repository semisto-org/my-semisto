import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { GuideChapterLink, SemosGuideChapter } from "../../api/mySemosGuide";
import { waitFocus } from "../../test/waitFor";
import { stubSemos, type Answer } from "../../test/semosStub";

const chapterLink = (key: string, number: number, title: string): GuideChapterLink => ({ key, number, title, summary: `Le résumé de ${title.toLowerCase()}.` });
const WHY = chapterLink("why", 1, "Pourquoi les Semos");
const WIN = chapterLink("earn", 2, "Gagner des Semos");
const SPEND = chapterLink("spend", 3, "Dépenser ses Semos");

const chapter = (c: Partial<SemosGuideChapter>): SemosGuideChapter => ({
  ...WIN, paragraphs: [{ text: "Une heure donnée vaut un Semos.", soon: false }, { text: "La part offerte aux client·es.", soon: true }],
  personal: [], invite_to_activate: false, charter: null, outlets: null, journal: null, questions: null, previous: WHY, next: SPEND, ...c,
});

function stub(route: (url: string) => Answer | undefined) {
  return stubSemos((url) => route(url));
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Le guide des Semos", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le sommaire, puis une recherche qui va dans l'URL et dont le compte prend le focus", async () => {
    const calls = stub((url) => {
      if (url.endsWith("/my/semos/guide")) return { status: 200, body: { my_semos_guide: { query: null, chapters: [WHY, WIN, SPEND], results: null } } };
      if (url.includes("/my/semos/guide?q=")) return { status: 200, body: { my_semos_guide: { query: "fonte", chapters: [WHY, WIN, SPEND], results: [WIN] } } };
    });
    const router = renderPage("/semos/guide");
    await waitFocus("heading", { level: 1, name: "Le guide des Semos" });
    const tableOfContents = await screen.findByRole("region", { name: "Sommaire" });
    const links = within(tableOfContents).getAllByRole("link");
    expect(links).toHaveLength(3);
    expect(links[1]).toHaveAttribute("href", "/semos/guide/earn");
    expect(links[1]).toHaveAccessibleName(/Chapitre 2 :\s*Gagner des Semos/);

    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher dans le guide" }), { target: { value: "  fonte " } });
    fireEvent.click(screen.getByRole("button", { name: "Chercher" }));
    const account = await screen.findByText("Un chapitre parle de « fonte ».");
    await waitFor(() => expect(account).toHaveFocus());
    expect(router.state.location.search).toBe("?q=fonte");
    expect(calls.some((a) => a.url.endsWith("/my/semos/guide?q=fonte"))).toBe(true);
    const results = screen.getByRole("region", { name: "Résultats" });
    expect(within(results).getAllByRole("link", { name: /Gagner des Semos/ })).toHaveLength(1);
    expect(within(results).getByRole("link", { name: "Revenir au sommaire" })).toHaveAttribute("href", "/semos/guide");
  });

  it("un chapitre : « Pour toi », un paragraphe pas encore en service, les voisins", async () => {
    stub((url) => {
      if (url.endsWith("/my/semos/guide/earn")) return { status: 200, body: { my_semos_guide_chapter: chapter({ personal: ["Tu as donné 120 h avant l'ouverture des Semos."] }) } };
    });
    renderPage("/semos/guide/earn");
    await waitFocus("heading", { level: 1, name: "Gagner des Semos" });
    expect(screen.getByText("Chapitre 2")).toBeInTheDocument();
    const forYou = screen.getByRole("complementary", { name: "Pour toi" });
    expect(within(forYou).getByText("Tu as donné 120 h avant l'ouverture des Semos.")).toBeInTheDocument();
    const paragraphs = screen.getAllByTestId("semos-guide-paragraph");
    expect(paragraphs[1]).toHaveTextContent("La part offerte aux client·es.Pas encore en service");
    const nav = screen.getByRole("navigation", { name: "Chapitres du guide" });
    expect(within(nav).getByRole("link", { name: /Chapitre précédent\s*Pourquoi les Semos/ })).toHaveAttribute("href", "/semos/guide/why");
    expect(within(nav).getByRole("link", { name: /Chapitre suivant ›\s*Dépenser ses Semos/ })).toHaveAttribute("href", "/semos/guide/spend");
  });

  it("sans portefeuille, l'invitation à l'activer mène à la charte ; la table des débouchés et le lien vers la marketplace", async () => {
    stub((url) => {
      if (url.endsWith("/my/semos/guide/spend"))
        return {
          status: 200,
          body: {
            my_semos_guide_chapter: chapter({
              ...SPEND, previous: WIN, next: null, invite_to_activate: true,
              outlets: [{ id: 7, title: "Godet de pommier", pole: "Pépinière", price_cents: 150, limits: "5 par an · plus que 3" }],
            }),
          },
        };
    });
    renderPage("/semos/guide/spend");
    await waitFocus("heading", { level: 1, name: "Dépenser ses Semos" });
    const forYou = screen.getByRole("complementary", { name: "Pour toi" });
    expect(within(forYou).getByText("Ton portefeuille n'est pas encore ouvert.")).toBeInTheDocument();
    expect(within(forYou).getByRole("link", { name: "Activer mon portefeuille" })).toHaveAttribute("href", "/semos/charter");
    const table = screen.getByRole("table", { name: "Les débouchés en Semos" });
    expect(within(table).getAllByRole("columnheader").map((th) => th.textContent)).toEqual(["Débouché", "Pôle", "Semos", "Plafond"]);
    expect(within(table).getByRole("row", { name: /Godet de pommier Pépinière 1,5 5 par an · plus que 3/ })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Dépenser mes Semos dans la marketplace" })).toHaveAttribute("href", "/marketplace?filter=semisto");
    expect(screen.queryByRole("link", { name: /Chapitre suivant/ })).toBeNull();
  });

  it("le journal, la FAQ et la charte", async () => {
    stub((url) => {
      if (url.endsWith("/my/semos/guide/journal"))
        return { status: 200, body: { my_semos_guide_chapter: chapter({ key: "journal", title: "Le journal", journal: [{ date: "2027-01-01", date_text: "1 janvier 2027", lines: ["La fonte mensuelle passe de 3 % à 2 %."], upcoming: true }] }) } };
      if (url.endsWith("/my/semos/guide/faq"))
        return { status: 200, body: { my_semos_guide_chapter: chapter({ key: "faq", title: "Questions", questions: [{ question: "Les Semos sont-ils de l'argent ?", answer: "Non." }] }) } };
      if (url.endsWith("/my/semos/guide/charter"))
        return { status: 200, body: { my_semos_guide_chapter: chapter({ key: "charter", title: "La charte", charter: { title: "La charte des Semos", articles: [{ number: 1, title: "Ce que sont les Semos", body: "Du temps reconnu." }] } }) } };
    });
    const router = renderPage("/semos/guide/journal");
    await waitFocus("heading", { level: 1, name: "Le journal" });
    const entry = screen.getByTestId("semos-guide-journal-entry");
    expect(entry).toHaveTextContent("1 janvier 2027à venir");
    expect(within(entry).getByText("1 janvier 2027").closest("time")).toHaveAttribute("datetime", "2027-01-01");

    await router.navigate("/semos/guide/faq");
    await waitFocus("heading", { level: 1, name: "Questions" });
    const question = screen.getByText("Les Semos sont-ils de l'argent ?");
    expect(question.closest("details")).not.toHaveAttribute("open");

    await router.navigate("/semos/guide/charter");
    await waitFocus("heading", { level: 1, name: "La charte" });
    expect(screen.getByRole("heading", { level: 2, name: "La charte des Semos" })).toBeInTheDocument();
    expect(within(screen.getByTestId("semos-charter")).getByText("Du temps reconnu.")).toBeInTheDocument();
  });

  it("un chapitre inconnu, ou les Semos pas encore ouverts", async () => {
    stub((url) => {
      if (url.endsWith("/my/semos/guide/inconnu")) return { status: 404, body: { error: { code: "not_found" } } };
      if (url.endsWith("/my/semos/guide")) return { status: 404, body: { error: { code: "not_open" } } };
    });
    const router = renderPage("/semos/guide/inconnu");
    await waitFocus("heading", { level: 1, name: "Chapitre introuvable" });
    await router.navigate("/semos/guide");
    expect(await screen.findByTestId("semos-guide-not-open")).toHaveTextContent("Les Semos ne sont pas encore ouverts.");
  });
});
