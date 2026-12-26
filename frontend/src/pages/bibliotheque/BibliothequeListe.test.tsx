import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { repondreSommaireVide } from "../../test/sommaireVide";
import type { DossierBibliotheque, ItemBibliotheque } from "../../api/bibliotheque";
import { quandLisible, resume, trier } from "./Bibliotheque";

// La Bibliothèque à la manière des Documents de Claudy : l'arbre à gauche, le
// résumé sous le titre, les dossiers puis les fichiers en listes, le tri,
// la recherche et la zone de dépôt d'un dossier vide.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }], grants: [],
  },
};

const ITEMS: ItemBibliotheque[] = [
  { id: 30, title: "PV", type: "vault", created_at: "2026-11-01T10:00:00Z", updated_at: "2026-11-01T10:00:00Z", contents: { folders: 2, files: 5 } },
  { id: 31, title: "Archives", type: "vault", created_at: "2026-11-01T10:00:00Z", updated_at: "2026-11-02T10:00:00Z", contents: { folders: 0, files: 0 }, restricted: true },
  {
    id: 40, title: "Budget.pdf", type: "upload", created_at: "2026-11-16T10:00:00Z", updated_at: "2026-11-16T10:00:00Z",
    creator: { id: 1, name: "Léa" }, file: { filename: "Budget.pdf", byte_size: 2_621_440, content_type: "application/pdf", download_url: "https://exemple.org/dl/40" },
  },
  {
    id: 41, title: "Affiche.jpg", type: "upload", created_at: "2026-12-01T10:00:00Z", updated_at: "2026-12-01T10:00:00Z",
    creator: { id: 2, name: "Tom" }, file: { filename: "Affiche.jpg", byte_size: 40_960, content_type: "image/jpeg", download_url: "https://exemple.org/dl/41" },
  },
];

const DOSSIER: DossierBibliotheque = {
  id: 20, title: "Gouvernance", root: false, writable: true, groups: [], inherited_restriction: null,
  breadcrumb: [{ id: 10, title: "Bibliothèque" }, { id: 20, title: "Gouvernance" }],
  items: ITEMS,
};

const ARBRE = [
  { id: 10, title: "Bibliothèque", path: [], root: true, restricted: false, parent_id: null, files_count: 0 },
  { id: 20, title: "Gouvernance", path: ["Bibliothèque"], root: false, restricted: false, parent_id: 10, files_count: 2 },
  { id: 30, title: "PV", path: ["Bibliothèque", "Gouvernance"], root: false, restricted: false, parent_id: 20, files_count: 5 },
  { id: 50, title: "Academy", path: ["Bibliothèque"], root: false, restricted: false, parent_id: 10, files_count: 0 },
  { id: 51, title: "Supports", path: ["Bibliothèque", "Academy"], root: false, restricted: false, parent_id: 50, files_count: 3 },
];

function stub(dossier: DossierBibliotheque = DOSSIER) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^.*\/api\/v1/, "");
      if (chemin === "/my/library/folders") return json({ folders: ARBRE });
      if (chemin.startsWith("/my/library/search"))
        return json({ items: [{ ...ITEMS[2], folder: { id: 30, title: "PV", path: ["Bibliothèque", "Gouvernance"] } }] });
      if (chemin === `/my/library/folders/${dossier.id}`) return json({ bibliotheque: dossier });
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
}

function renderPage(entree: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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

describe("Bibliothèque, vue d'un dossier", () => {
  it("résume le dossier, montre la liste des dossiers et celle des fichiers", async () => {
    stub();
    renderPage("/bibliotheque/dossiers/20");
    expect(await screen.findByRole("heading", { name: "Gouvernance" })).toBeInTheDocument();
    expect(screen.getByText("2 dossiers · 2 fichiers (2,5 Mo)")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: /PV.*2 dossiers · 5 fichiers/ })).toHaveAttribute("href", "/bibliotheque/dossiers/30");
    expect(screen.getByRole("link", { name: /Archives.*Vide/ })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Télécharger Budget.pdf" })).toHaveAttribute("href", "https://exemple.org/dl/40");
    expect(screen.getByText(/PDF · 2,5 Mo · ajouté par Léa le 16 nov/)).toBeInTheDocument();
  });

  it("sur mobile, l'arbre s'ouvre par un bouton et se referme en changeant de dossier", async () => {
    stub();
    const router = renderPage("/bibliotheque/dossiers/20");
    const bouton = await screen.findByRole("button", { name: "Parcourir les dossiers" });
    expect(bouton).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(bouton);
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    await router.navigate("/bibliotheque/corbeille");
    await waitFor(() => expect(screen.getByRole("button", { name: "Parcourir les dossiers" })).toHaveAttribute("aria-expanded", "false"));
  });

  it("l'arbre déplie le chemin du dossier ouvert et le surligne", async () => {
    stub();
    renderPage("/bibliotheque/dossiers/20");
    const arbre = await screen.findByRole("navigation", { name: "Dossiers de la Bibliothèque" });
    const courant = await within(arbre).findByRole("link", { name: /Gouvernance/ });
    expect(courant).toHaveAttribute("aria-current", "page");
    expect(within(arbre).getByRole("link", { name: /PV/ })).toBeInTheDocument();
    expect(within(arbre).queryByRole("link", { name: /Supports/ })).toBeNull();
    fireEvent.click(within(arbre).getByRole("button", { name: "Déplier Academy" }));
    expect(within(arbre).getByRole("link", { name: /^Supports$/ })).toBeInTheDocument();
  });

  it("trie par taille et cherche dans les sous-dossiers", async () => {
    const appels = stub();
    renderPage("/bibliotheque/dossiers/20");
    await screen.findByRole("heading", { name: "Gouvernance" });
    fireEvent.click(screen.getByRole("button", { name: "Taille" }));
    const liens = screen.getAllByRole("link", { name: /\.(pdf|jpg)/ }).filter((l) => !l.getAttribute("aria-label"));
    expect(liens.map((l) => l.textContent)).toEqual([expect.stringContaining("Budget.pdf"), expect.stringContaining("Affiche.jpg")]);

    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher un élément par son nom" }), { target: { value: "budget" } });
    expect(await screen.findByText("1 résultat")).toBeInTheDocument();
    expect(screen.getByText(/Dans Gouvernance › PV/)).toBeInTheDocument();
    await waitFor(() => expect(appels.some((u) => u.includes("/my/library/search?q=budget&folder_id=20"))).toBe(true));
  });

  it("un dossier vide devient une zone de dépôt", async () => {
    stub({ ...DOSSIER, items: [] });
    renderPage("/bibliotheque/dossiers/20");
    expect(await screen.findByText("Ce dossier est vide.")).toBeInTheDocument();
    expect(screen.getByRole("heading", { name: "Glisse des fichiers ici" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "choisis-les sur ton ordinateur" })).toBeInTheDocument();
  });
});

describe("Bibliothèque, petites règles", () => {
  it("dit quand un élément a été ajouté", () => {
    const maintenant = new Date("2026-12-15T18:00:00");
    expect(quandLisible("2026-12-15T16:37:00", maintenant)).toBe("aujourd’hui à 16:37");
    expect(quandLisible("2026-12-14T09:05:00", maintenant)).toMatch(/^hier à 09:05$/);
    expect(quandLisible("2025-03-03T09:05:00", maintenant)).toMatch(/^le 3 mars 2025$/);
  });

  it("résume et trie", () => {
    expect(resume([])).toBe("Ce dossier est vide.");
    expect(trier(ITEMS, "recents").map((i) => i.id)).toEqual([41, 40, 31, 30]);
    expect(trier(ITEMS, "nom").map((i) => i.title)).toEqual(["Affiche.jpg", "Archives", "Budget.pdf", "PV"]);
  });
});
