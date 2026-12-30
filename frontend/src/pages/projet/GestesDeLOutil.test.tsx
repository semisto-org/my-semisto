import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MessagesDuProjet } from "../../api/projectMessages";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const donnees = (writable: boolean): MessagesDuProjet => ({
  projet: { id: 7, name: "Verger d'Erpent", hub_id: 1, archived: false, writable },
  outils: { taches: null, documents: null },
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
  categories: [],
  messages: [],
});

function stub({ writable, signetEnEchec = false }: { writable: boolean; signetEnEchec?: boolean }) {
  const appels: { methode: string; url: string; hub: string | null }[] = [];
  let signet = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const methode = init?.method ?? "GET";
      appels.push({ methode, url, hub: new Headers(init?.headers).get("X-Hub-Id") });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/recordings/72/gestures"))
        return Promise.resolve(
          new Response(
            JSON.stringify({ recording_id: 72, writable, movable: false, copyable: false, spotlightable: false, spotlighted: false, unspotlightable: false, shareable: false, minutes_only: false, bookmarked: signet, public_link: null, destinations: [], events: [], notified: null }),
            { status: 200 },
          ),
        );
      if (url.endsWith("/recordings/72/bookmark")) {
        if (signetEnEchec) return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: 500 }));
        signet = methode === "POST";
        return Promise.resolve(new Response(JSON.stringify({ bookmarked: signet, id: 72 }), { status: methode === "POST" ? 201 : 200 }));
      }
      if (url.includes("/my/projects/7/messages")) return Promise.resolve(new Response(JSON.stringify({ project_messages: donnees(writable) }), { status: 200 }));
      return Promise.resolve(new Response("{}", { status: 404 }));
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/projects/7/messages"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

async function ouvrirMenu() {
  const bouton = await screen.findByRole("button", { name: "Plus d'actions" });
  fireEvent.click(bouton);
  const menu = await screen.findByRole("menu", { name: "Plus d'actions" });
  return { bouton, menu };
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
    const { menu } = await ouvrirMenu();
    expect(within(menu).getByRole("menuitem", { name: "Mettre un signet" })).toBeInTheDocument();
    expect(within(menu).getByRole("menuitem", { name: "Copier le lien" })).toBeInTheDocument();
  });

  it("pose puis retire le signet du recording du tableau, aussi pour un lecteur", async () => {
    const appels = stub({ writable: false });
    renderPage();
    expect(screen.queryByRole("link", { name: /Nouveau message/ })).toBeNull();

    let { menu } = await ouvrirMenu();
    const pose = within(menu).getByRole("menuitem", { name: "Mettre un signet" });
    expect(pose).toHaveAttribute("aria-pressed", "false");
    fireEvent.click(pose);
    await waitFor(() => expect(appels.find((a) => a.methode === "POST" && a.url.endsWith("/recordings/72/bookmark"))?.hub).toBe("1"));

    ({ menu } = await ouvrirMenu());
    const retire = within(menu).getByRole("menuitem", { name: "Retirer le signet" });
    expect(retire).toHaveAttribute("aria-pressed", "true");
    fireEvent.click(retire);
    await waitFor(() => expect(appels.some((a) => a.methode === "DELETE" && a.url.endsWith("/recordings/72/bookmark"))).toBe(true));

    ({ menu } = await ouvrirMenu());
    expect(within(menu).getByRole("menuitem", { name: "Mettre un signet" })).toBeInTheDocument();
  });

  it("un signet refusé le dit", async () => {
    stub({ writable: true, signetEnEchec: true });
    renderPage();
    const { menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Mettre un signet" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Le signet n'a pas pu être enregistré.");
  });

  it("copie le lien de l'écran et l'annonce", async () => {
    stub({ writable: true });
    const ecrire = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, "clipboard", { value: { writeText: ecrire }, configurable: true });
    renderPage();
    const { menu } = await ouvrirMenu();
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Copier le lien" }));
    await waitFor(() => expect(ecrire).toHaveBeenCalledWith(window.location.href));
    await waitFor(() => expect(document.querySelector('p.sr-only[role="status"]')?.textContent).toBe("Lien copié."));
  });

  it("Échap ferme le menu et rend le focus au bouton ···", async () => {
    stub({ writable: true });
    renderPage();
    const { bouton, menu } = await ouvrirMenu();
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    fireEvent.keyDown(menu, { key: "Escape" });
    expect(screen.queryByRole("menu")).toBeNull();
    expect(document.activeElement).toBe(bouton);
  });
});
