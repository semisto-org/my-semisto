import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectMessages } from "../../api/projectMessages";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const data = (writable: boolean): ProjectMessages => ({
  projet: { id: 7, name: "Verger d'Erpent", hub_id: 1, archived: false, writable },
  outils: { taches: null, documents: null },
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
  categories: [],
  messages: [],
});

function stub({ writable, bookmarkInFailure = false }: { writable: boolean; bookmarkInFailure?: boolean }) {
  const calls: { methode: string; url: string; hub: string | null }[] = [];
  let bookmark = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ methode: method, url, hub: new Headers(init?.headers).get("X-Hub-Id") });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.endsWith("/recordings/72/gestures"))
        return Promise.resolve(
          new Response(
            JSON.stringify({ recording_id: 72, writable, movable: false, copyable: false, spotlightable: false, spotlighted: false, unspotlightable: false, shareable: false, minutes_only: false, bookmarked: bookmark, public_link: null, destinations: [], events: [], notified: null }),
            { status: 200 },
          ),
        );
      if (url.endsWith("/recordings/72/bookmark")) {
        if (bookmarkInFailure) return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: 500 }));
        bookmark = method === "POST";
        return Promise.resolve(new Response(JSON.stringify({ bookmarked: bookmark, id: 72 }), { status: method === "POST" ? 201 : 200 }));
      }
      if (url.includes("/my/projects/7/messages")) return Promise.resolve(new Response(JSON.stringify({ project_messages: data(writable) }), { status: 200 }));
      return Promise.resolve(new Response("{}", { status: 404 }));
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/projects/7/messages"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

async function openMenu() {
  const button = await screen.findByRole("button", { name: "Plus d'actions" });
  fireEvent.click(button);
  const menu = await screen.findByRole("menu", { name: "Plus d'actions" });
  return { bouton: button, menu };
}

describe("Gestes d'outil (signet et lien) de l'en-tête des Messages", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it("les gestes sont derrière ···, pas en ligne toujours visible", async () => {
    stub({ writable: true });
    renderPage();
    await screen.findByRole("button", { name: "Plus d'actions" });
    expect(screen.queryByRole("button", { name: "Mettre un signet" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Copier le lien" })).toBeNull();
    const { menu } = await openMenu();
    expect(within(menu).getByRole("menuitem", { name: "Mettre un signet" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
  });

  it("pose puis retire le signet du recording du tableau, aussi pour un lecteur", async () => {
    const calls = stub({ writable: false });
    renderPage();
    expect(screen.queryByRole("link", { name: /Nouveau message/ })).toBeNull();

    let { menu } = await openMenu();
    const set = within(menu).getByRole("menuitem", { name: "Mettre un signet" });
    expect(set).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(set);
    await waitFor(() => expect(calls.find((a) => a.methode === "POST" && a.url.endsWith("/recordings/72/bookmark"))?.hub).toBe("1"));

    ({ menu } = await openMenu());
    const removed = within(menu).getByRole("menuitem", { name: "Retirer le signet" });
    expect(removed).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(removed);
    await waitFor(() => expect(calls.some((a) => a.methode === "DELETE" && a.url.endsWith("/recordings/72/bookmark"))).toBe(true));

    ({ menu } = await openMenu());
    expect(within(menu).getByRole("menuitem", { name: "Mettre un signet" })).toBeInTheDocument();
  });

  it("un signet refusé le dit", async () => {
    stub({ writable: true, bookmarkInFailure: true });
    renderPage();
    const { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre un signet" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le signet n'a pas pu être enregistré.");
  });

  it("copie le lien de l'écran et l'annonce", async () => {
    stub({ writable: true });
    const write = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: write }, configurable: true });
    renderPage();
    const { menu } = await openMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Copier le lien" }));
    await waitFor(() => expect(write).toHaveBeenCalledWith(window.location.href));
    await waitFor(() => expect(document.querySelector('p.sr-only[role="status"]')?.textContent).toBe("Lien copié."));
  });

  it("Échap ferme le menu et rend le focus au bouton ···", async () => {
    stub({ writable: true });
    renderPage();
    const { bouton: button, menu } = await openMenu();
    expect(button).toHaveAttribute("aria-expanded", "true");
    fireEvent.keyDown(menu, { key: "Escape" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(button);
  });
});
