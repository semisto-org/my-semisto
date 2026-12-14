import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { initialeDuHub } from "../../app/Shell";
import type { HubPage } from "../../api/hubPage";
import { repondreSommaireVide } from "../../test/sommaireVide";

// The hub page (#376): its four blocks, the empty ones left out, the links, « Mes hubs » in the shell, and a hub I am
// not a member of. Fictional hubs and people.

const HUBS = [
  { id: 1, name: "Semisto Wallonie", role: "admin", default: true },
  { id: 2, name: "Semisto Catalunya", role: "member", default: false },
];

const me = (hubs = HUBS) => ({
  me: {
    id: 7, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "human",
    current_hub: { id: 1, name: "Semisto Wallonie" }, hubs, grants: [],
  },
});

const PLEINE: HubPage = {
  id: 1,
  name: "Semisto Wallonie",
  news: { id: 41, title: "Mille arbres plantés", published_on: "2026-12-01", month: "décembre", lead: "Retour sur la saison de plantation." },
  upcoming: [
    { id: 51, title: "Taille des fruitiers", starts_at: "2026-12-05T09:00:00+01:00", all_day: false, pole: { key: "academy", label: "Academy" }, openable: true, website_url: null },
    { id: 52, title: "Fête de fin d'année", starts_at: "2026-12-18T18:00:00+01:00", all_day: false, pole: null, openable: false, website_url: "https://exemple.org/fete" },
  ],
  newcomers: [{ id: 61, name: "Zoé Fictive", role: "Membre", commune: "Namur" }],
  admins: [
    { id: 7, name: "Léa", me: true },
    { id: 8, name: "Hugo", me: false },
  ],
};

type Appel = { url: string; method: string; body?: unknown };

function stub({ page = PLEINE, statut = 200, hubs = HUBS }: { page?: HubPage | null; statut?: number; hubs?: typeof HUBS } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(hubs));
      if (method === "POST" && url.endsWith("/my/messaging/pings")) return ok({ conversation: { lieu: "direct", id: 99 } });
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/hubs/") && url.endsWith("/page")) {
        if (statut !== 200) return ok({ error: { code: "not_found" } }, statut);
        return ok({ hub_page: page });
      }
      return ok({});
    }),
  );
  return appels;
}

function renderPage(chemin = "/hubs/1") {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Page du hub", () => {
  it("shows the four blocks, with their links, under « Mes hubs › name »", async () => {
    const appels = stub();
    renderPage();
    await waitFor(() => expect(screen.getByRole("heading", { level: 1, name: "Semisto Wallonie" })).toHaveFocus());
    expect(appels.some((a) => a.url === "/api/v1/my/hubs/1/page")).toBe(true);

    const fil = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(fil).getByRole("link", { name: "Mes hubs" })).toHaveAttribute("href", "/hubs");
    expect(within(fil).getByText("Semisto Wallonie")).toHaveAttribute("aria-current", "page");

    const nouvelles = screen.getByTestId("hub-nouvelles");
    expect(within(nouvelles).getByText("Nouvelles du mois · décembre")).toBeInTheDocument();
    expect(within(nouvelles).getByRole("heading", { level: 2, name: "Mille arbres plantés" })).toBeInTheDocument();
    expect(within(nouvelles).getByRole("link", { name: /Lire les nouvelles/ })).toHaveAttribute("href", "/news/41");

    expect(screen.getByRole("link", { name: "Agenda de Semisto Wallonie" })).toHaveAttribute("href", "/agenda?hub=1");
    const agenda = screen.getByTestId("hub-agenda");
    const [premier, second] = within(agenda).getAllByRole("link") as [HTMLElement, HTMLElement];
    expect(premier).toHaveAttribute("href", "/ouvrir/recording/51");
    expect(premier.textContent).toContain("Sam. 5 déc.");
    expect(within(premier).getByText("Academy")).toBeInTheDocument();
    expect(second).toHaveAttribute("href", "https://exemple.org/fete");
    expect(second).toHaveAttribute("target", "_blank");

    expect(screen.getByRole("link", { name: "Annuaire" })).toHaveAttribute("href", "/member/directory");
    const nouveau = within(screen.getByTestId("hub-nouveaux")).getByRole("link");
    expect(nouveau).toHaveAttribute("href", "/member/directory/61");
    expect(nouveau.textContent).toContain("Membre, Namur");

    const admins = screen.getByTestId("hub-admins");
    expect(within(admins).getByRole("heading", { level: 2, name: "Admins du hub" })).toBeInTheDocument();
    const lignes = within(admins).getAllByRole("listitem");
    expect(lignes).toHaveLength(2);
    expect(lignes[0]?.textContent).toContain("Léa (toi)");
    expect(lignes[1]?.textContent).toContain("Hugo");
  });

  it("« Écris-leur dans la Messagerie » opens one direct message with the other admins", async () => {
    const appels = stub();
    const router = renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Écris-leur dans la Messagerie." }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/messagerie/direct/99"));
    expect(appels.find((a) => a.method === "POST")).toMatchObject({ url: "/api/v1/my/messaging/pings", body: { user_ids: [8] } });
  });

  it("leaves out every empty block, and the message line when I am the only admin", async () => {
    stub({ page: { id: 2, name: "Semisto Catalunya", news: null, upcoming: null, newcomers: null, admins: [{ id: 7, name: "Léa", me: true }] } });
    renderPage("/hubs/2");
    await screen.findByRole("heading", { level: 1, name: "Semisto Catalunya" });
    expect(screen.queryByTestId("hub-nouvelles")).toBeNull();
    expect(screen.queryByTestId("hub-agenda")).toBeNull();
    expect(screen.queryByTestId("hub-nouveaux")).toBeNull();
    expect(screen.queryByRole("heading", { name: "Bientôt au hub" })).toBeNull();
    expect(screen.queryByRole("button", { name: /Écris-leur/ })).toBeNull();
    expect(screen.getByTestId("hub-admins")).toBeInTheDocument();
  });

  it("a hub I am not a member of reads as not found, never another hub's content", async () => {
    stub({ statut: 404 });
    renderPage("/hubs/999");
    await screen.findByRole("heading", { level: 1, name: "Hub introuvable" });
    expect(screen.getByTestId("hub-introuvable")).toBeInTheDocument();
    expect(screen.queryByTestId("hub-nouvelles")).toBeNull();
  });

  it("the sidebar lists « Mes hubs », the open one marked current", async () => {
    stub();
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Semisto Wallonie" });
    const rail = screen.getByTestId("rail-mes-hubs");
    expect(rail).toHaveAttribute("role", "group");
    const liens = within(rail).getAllByRole("link");
    expect(liens.map((l) => [l.getAttribute("aria-label"), l.getAttribute("href"), l.textContent])).toEqual([
      ["Semisto Catalunya", "/hubs/2", "C"],
      ["Semisto Wallonie", "/hubs/1", "W"],
    ]);
    expect(liens[1]).toHaveAttribute("aria-current", "page");
    expect(liens[0]).not.toHaveAttribute("aria-current");
  });

  it("with a single hub, the sidebar shows that hub with no group title", async () => {
    stub({ hubs: HUBS.slice(0, 1) });
    renderPage();
    await screen.findByRole("heading", { level: 1, name: "Semisto Wallonie" });
    const rail = screen.getByTestId("rail-mes-hubs");
    expect(rail).not.toHaveAttribute("role");
    expect(within(rail).getAllByRole("link").map((l) => l.getAttribute("href"))).toEqual(["/hubs/1"]);

    fireEvent.click(screen.getByRole("button", { name: /^Plus/ }));
    const plus = await screen.findByTestId("plus-mes-hubs");
    expect(within(plus).queryByText("Mes hubs")).toBeNull();
    expect(within(plus).getByRole("link", { name: /Semisto Wallonie/ })).toHaveAttribute("aria-current", "page");
  });

  it("the hub initial skips the « Semisto » prefix", () => {
    expect(initialeDuHub("Semisto Wallonie")).toBe("W");
    expect(initialeDuHub("semisto bruxelles")).toBe("B");
    expect(initialeDuHub("Les 4 Sources")).toBe("L");
  });
});
