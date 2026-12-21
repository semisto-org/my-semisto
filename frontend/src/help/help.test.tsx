import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, MemoryRouter, Navigate, RouterProvider, type RouteObject } from "react-router";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import { EXPANDED_KEY } from "../app/MyBar";
import { ARTICLES, findArticle, GENERAL_ARTICLE } from "./articles";
import { GuidedTour, place, visibleTarget } from "./GuidedTour";
import { HelpEntry, HelpPanel, useHelpPanel, useHelpShortcut } from "./HelpPanel";

// jsdom lays nothing out: an element counts as visible when it carries
// `data-visible`, with a box of 100 × 40 at the top left.
const rect = { x: 20, y: 20, top: 20, left: 20, width: 100, height: 40, right: 120, bottom: 60, toJSON: () => ({}) } as DOMRect;
function layOut() {
  vi.spyOn(HTMLElement.prototype, "getClientRects").mockImplementation(function (this: HTMLElement) {
    return (this.closest("[data-visible]") ? [rect] : []) as unknown as DOMRectList;
  });
  vi.spyOn(HTMLElement.prototype, "getBoundingClientRect").mockImplementation(() => rect);
}

function wide(yes: boolean) {
  vi.stubGlobal("matchMedia", (q: string) => ({
    matches: q.includes("min-width") ? yes : q.includes("max-width") ? !yes : false,
    media: q,
    addEventListener() {},
    removeEventListener() {},
  }));
}

function Harness() {
  const help = useHelpPanel();
  useHelpShortcut(help, true);
  return (
    <>
      <div data-shell-fond="">
        <HelpEntry help={help} className="" />
        <div data-visible="" data-help="tasks-summary">3 listes</div>
        <div data-visible="" data-help="tasks-filters">Filtres</div>
        {/* Present but hidden: its step is skipped. */}
        <div data-help="tasks-new-list">Nouvelle liste</div>
        <input aria-label="Un champ" />
      </div>
      <HelpPanel help={help} />
      {help.tour && <GuidedTour steps={help.tour} onClose={help.endTour} />}
    </>
  );
}

describe("les articles d'aide", () => {
  it("trouve l'article de l'écran, ou l'aide générale", () => {
    expect(findArticle("/meetings/12").id).toBe("meeting");
    expect(findArticle("/events/12").id).toBe("meeting");
    expect(findArticle("/academy/sessions/7").id).toBe("academy-session");
    expect(findArticle("/academy/sessions/7/taches").id).toBe("academy-session");
    expect(findArticle("/tasks").id).toBe("collective-tasks");
    expect(findArticle("/tasks/todolists/3").id).toBe("collective-tasks");
    expect(findArticle("/bibliotheque").id).toBe("library");
    expect(findArticle("/bibliotheque/dossiers/9/").id).toBe("library");
    expect(findArticle("/bibliotheque/corbeille").id).toBe("general");
    expect(findArticle("/design-system")).toBe(GENERAL_ARTICLE);
  });

  it("chaque article a un texte, des rubriques et une visite complète", () => {
    for (const a of [GENERAL_ARTICLE, ...ARTICLES]) {
      expect(a.intro.length, a.id).toBeGreaterThan(40);
      expect(a.sections.length, a.id).toBeGreaterThan(0);
      for (const s of a.sections) expect(s.points.length, `${a.id} › ${s.title}`).toBeGreaterThan(0);
      // A tour is optional (the search has no screen of its own), never empty.
      if (a.tour) expect(a.tour.length, a.id).toBeGreaterThan(0);
      for (const step of a.tour ?? []) {
        expect(step.title, a.id).not.toBe("");
        expect(step.text.length, `${a.id} › ${step.title}`).toBeGreaterThan(20);
        // Every selector parses.
        for (const sel of Array.isArray(step.target) ? step.target : [step.target]) expect(() => document.querySelector(sel), sel).not.toThrow();
      }
    }
  });

  it("dit toujours « forêt comestible », jamais « forêt » seul", () => {
    const texte = JSON.stringify([GENERAL_ARTICLE, ...ARTICLES].map((a) => [a.intro, a.sections, a.tour]));
    expect(texte).not.toMatch(/forêts?(?! comestibles?)/i);
  });
});

// Every screen of the shell gets its own article. Screens not written yet are
// listed here by path prefix, section by section, and the list only shrinks.
const NOT_YET = [/^\/projets\/\d+\/participants/, /^\/academy/, /^\/administratif/, /^\/finances/, /^\/member/, /^\/semos/, /^\/marketplace/, /^\/news/, /^\/contacts/, /^\/bibliotheque\/(corbeille|documents|fichiers|liens)/, /^\/playbook/, /^\/rapports/, /^\/everything/, /^\/activity/, /^\/my\//, /^\/people/, /^\/bookmarks/, /^\/brouillons/, /^\/account/, /^\/hub\//, /^\/network/, /^\/outils/, /^\/chats/, /^\/timesheets/, /^\/bienvenue/, /^\/conges-scolaires/];
// Screens that keep the general article on purpose.
const GENERAL_ON_PURPOSE = ["/design-system", "/1"];

function shellPaths(): string[] {
  const shell = (routes as RouteObject[]).find((r) => r.path === "/")!;
  return (shell.children ?? [])
    .filter((r) => r.path && !(r.element && (r.element as { type?: unknown }).type === Navigate))
    .map((r) => "/" + r.path!.replace(/\/\*$/, "").replace(/\/:\w+\?/g, "").replace(/:\w+/g, "1").replace(/^\*$/, "1"));
}

describe("chaque écran a son aide", () => {
  it("donne à chaque écran de la coquille un article à lui", () => {
    const sans = shellPaths().filter((p) => !GENERAL_ON_PURPOSE.includes(p) && !NOT_YET.some((r) => r.test(p)) && findArticle(p).id === "general");
    expect(sans).toEqual([]);
  });
});

describe("la visite guidée", () => {
  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
  });

  it("place la carte sous l'élément, au-dessus faute de place, toujours dans l'écran", () => {
    const card = { width: 300, height: 200 };
    expect(place({ top: 100, left: 50, width: 200, height: 40 }, card, 1200, 800).side).toBe("dessous");
    expect(place({ top: 700, left: 50, width: 200, height: 40 }, card, 1200, 800).side).toBe("dessus");
    const aDroite = place({ top: 100, left: 1100, width: 80, height: 40 }, card, 1200, 800);
    expect(aDroite.left + card.width).toBeLessThanOrEqual(1200 - 16);
    expect(place({ top: 0, left: 0, width: 1200, height: 800 }, card, 1200, 800).side).toBe("dedans");
    expect(place(null, card, 1200, 800).side).toBe("centre");
  });

  it("ne vise que les éléments visibles", () => {
    layOut();
    document.body.innerHTML = '<div data-help="a">caché</div><div data-visible="" data-help="b">vu</div>';
    expect(visibleTarget(['[data-help="a"]', '[data-help="b"]'])?.textContent).toBe("vu");
    expect(visibleTarget('[data-help="a"]')).toBeNull();
    expect(visibleTarget("[[invalide")).toBeNull();
    document.body.innerHTML = "";
  });

  it("« Montre-moi » masque l'aide et fait le tour des seuls éléments présents", async () => {
    layOut();
    wide(true);
    render(
      <MemoryRouter initialEntries={["/tasks"]}>
        <Harness />
      </MemoryRouter>,
    );
    const entree = screen.getByRole("button", { name: "Aide sur cet écran : Les tâches du collectif" });
    fireEvent.click(entree);
    const panneau = screen.getByTestId("panneau-aide");
    expect(within(panneau).getByRole("heading", { level: 2 })).toHaveTextContent("Les tâches du collectif");
    expect(entree).toHaveAttribute("aria-expanded", "true");

    fireEvent.click(within(panneau).getByRole("button", { name: "Montre-moi" }));
    expect(screen.queryByTestId("panneau-aide")).not.toBeInTheDocument();
    const carte = screen.getByRole("dialog");
    // Two steps only: the summary and the filters; the list cards and the hidden button are not there.
    expect(within(carte).getByTestId("visite-etape")).toHaveTextContent("Étape 1 sur 2");
    expect(within(carte).getByRole("heading")).toHaveTextContent("Où on en est");
    expect(screen.getByTestId("visite-projecteur")).toBeInTheDocument();
    await waitFor(() => expect(within(carte).getByRole("button", { name: "Suivant" })).toHaveFocus());
    // The page behind cannot be reached meanwhile.
    expect(entree.closest("[data-shell-fond]")).toHaveAttribute("inert");

    fireEvent.keyDown(carte, { key: "ArrowRight" });
    expect(within(carte).getByTestId("visite-etape")).toHaveTextContent("Étape 2 sur 2");
    fireEvent.click(within(carte).getByRole("button", { name: "Précédent" }));
    expect(within(carte).getByTestId("visite-etape")).toHaveTextContent("Étape 1 sur 2");
    fireEvent.click(within(carte).getByRole("button", { name: "Suivant" }));
    fireEvent.click(within(carte).getByRole("button", { name: "Terminer" }));

    expect(screen.queryByTestId("visite-guidee")).not.toBeInTheDocument();
    expect(entree.closest("[data-shell-fond]")).not.toHaveAttribute("inert");
    await waitFor(() => expect(entree).toHaveFocus());
  });

  it("Échap quitte la visite ; rien de visible : l'aide le dit", async () => {
    layOut();
    wide(true);
    render(
      <MemoryRouter initialEntries={["/bibliotheque"]}>
        <Harness />
      </MemoryRouter>,
    );
    fireEvent.click(screen.getByRole("button", { name: /Aide sur cet écran : La Bibliothèque/ }));
    fireEvent.click(screen.getByRole("button", { name: "Montre-moi" }));
    // No library element on this test page: the panel stays and says why.
    expect(screen.getByTestId("panneau-aide")).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Rien à montrer sur cet écran");
    fireEvent.keyDown(screen.getByTestId("panneau-aide"), { key: "Escape" });
    expect(screen.queryByTestId("panneau-aide")).not.toBeInTheDocument();
  });

  it("la touche ? ouvre et ferme l'aide, sauf dans un champ", () => {
    wide(true);
    render(
      <MemoryRouter initialEntries={["/tasks"]}>
        <Harness />
      </MemoryRouter>,
    );
    fireEvent.keyDown(screen.getByRole("textbox", { name: "Un champ" }), { key: "?" });
    expect(screen.queryByTestId("panneau-aide")).not.toBeInTheDocument();
    fireEvent.keyDown(document.body, { key: "?" });
    expect(screen.getByTestId("panneau-aide")).toBeInTheDocument();
    fireEvent.keyDown(document.body, { key: "?" });
    expect(screen.queryByTestId("panneau-aide")).not.toBeInTheDocument();
  });

  it("Échap dans la visite la quitte et rend le focus à l'entrée", async () => {
    layOut();
    wide(true);
    render(
      <MemoryRouter initialEntries={["/tasks"]}>
        <Harness />
      </MemoryRouter>,
    );
    const entree = screen.getByRole("button", { name: /Aide sur cet écran/ });
    fireEvent.click(entree);
    fireEvent.click(screen.getByRole("button", { name: "Montre-moi" }));
    fireEvent.keyDown(screen.getByRole("dialog"), { key: "Escape" });
    expect(screen.queryByTestId("visite-guidee")).not.toBeInTheDocument();
    await waitFor(() => expect(entree).toHaveFocus());
  });
});

// The real shell: the entry lives in My Bar (desktop) and in « Plus » (phone),
// and the panel follows the page.
const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [], espace_membre: false, active_member: true,
  },
};

function stub() {
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.endsWith("/my/bar")) return ok({ my_bar: { date: "2026-12-01", tasks: { today: 0, overdue: 0, week: 0 }, next_event: null, poles: [], events: [], hours_today: 0 } });
      return ok({});
    }),
  );
}

describe("l'aide dans la coquille", () => {
  beforeEach(() => {
    window.localStorage.clear();
    window.localStorage.setItem(EXPANDED_KEY, "1");
  });
  afterEach(() => {
    cleanup();
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
  });

  it("My Bar ouvre l'aide de l'écran ; elle suit la navigation", async () => {
    wide(true);
    stub();
    const router = createMemoryRouter(routes, { initialEntries: ["/agenda"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    const barre = await screen.findByRole("navigation", { name: "My Bar" });
    fireEvent.click(within(barre).getByRole("button", { name: /Aide sur cet écran/ }));
    const panneau = screen.getByTestId("panneau-aide");
    expect(panneau).toHaveAttribute("data-mode", "cote");
    expect(within(panneau).getByRole("heading", { level: 2 })).toHaveTextContent("L'agenda");
    await act(async () => {
      await router.navigate("/tasks");
    });
    expect(within(screen.getByTestId("panneau-aide")).getByRole("heading", { level: 2 })).toHaveTextContent("Les tâches du collectif");
    fireEvent.click(screen.getByRole("button", { name: "Fermer l'aide" }));
    expect(screen.queryByTestId("panneau-aide")).not.toBeInTheDocument();
  });

  it("sur téléphone, « Plus » ouvre l'aide en plein écran", async () => {
    wide(false);
    stub();
    const router = createMemoryRouter(routes, { initialEntries: ["/agenda"] });
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RouterProvider router={router} />
      </QueryClientProvider>,
    );
    fireEvent.click(await screen.findByRole("button", { name: /^Plus/ }));
    fireEvent.click(screen.getByRole("button", { name: /Aide sur cet écran/ }));
    const panneau = screen.getByTestId("panneau-aide");
    expect(panneau).toHaveAttribute("data-mode", "plein-ecran");
    expect(panneau).toHaveAttribute("aria-modal", "true");
  });
});
