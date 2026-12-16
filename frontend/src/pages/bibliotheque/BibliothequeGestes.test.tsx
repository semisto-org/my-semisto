import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { repondreSommaireVide } from "../../test/sommaireVide";
import type { DossierBibliotheque } from "../../api/bibliotheque";

// Les gestes de la Bibliothèque, d'après les Documents de Claudy : le menu ⋯,
// renommer, déplacer, la sélection multiple, la corbeille (avec « Annuler »),
// le zip d'une sélection et le glisser d'un élément sur un dossier de l'arbre.

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }], grants: [],
  },
};

const DOSSIER: DossierBibliotheque = {
  id: 20, title: "Gouvernance", root: false, writable: true, groups: [], inherited_restriction: null,
  breadcrumb: [{ id: 10, title: "Bibliothèque" }, { id: 20, title: "Gouvernance" }],
  items: [
    { id: 30, title: "PV", type: "vault", created_at: "2026-11-01T10:00:00Z", updated_at: "2026-11-01T10:00:00Z", contents: { folders: 0, files: 2 } },
    { id: 40, title: "Budget.pdf", type: "upload", created_at: "2026-11-16T10:00:00Z", updated_at: "2026-11-16T10:00:00Z", file: { filename: "Budget.pdf", byte_size: 2048, content_type: "application/pdf", download_url: "https://exemple.org/dl/40" } },
    { id: 41, title: "Charte", type: "document", created_at: "2026-11-16T10:00:00Z", updated_at: "2026-11-16T10:00:00Z" },
  ],
};

const ARBRE = [
  { id: 10, title: "Bibliothèque", path: [], root: true, restricted: false, parent_id: null, files_count: 0 },
  { id: 20, title: "Gouvernance", path: ["Bibliothèque"], root: false, restricted: false, parent_id: 10, files_count: 2 },
  { id: 30, title: "PV", path: ["Bibliothèque", "Gouvernance"], root: false, restricted: false, parent_id: 20, files_count: 2 },
  { id: 50, title: "Academy", path: ["Bibliothèque"], root: false, restricted: false, parent_id: 10, files_count: 0 },
];

type Appel = { chemin: string; methode: string; corps: unknown };

function stub() {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const chemin = url.replace(/^.*\/api\/v1/, "");
      const methode = init.method ?? "GET";
      if (methode !== "GET") appels.push({ chemin, methode, corps: JSON.parse(String(init.body ?? "{}")) });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (chemin === "/my/library/folders") return json({ folders: ARBRE });
      if (chemin === "/my/bibliotheque/dossiers/20") return json({ bibliotheque: DOSSIER });
      if (chemin === "/my/library/items/40") return json({ item: { ...DOSSIER.items[1], title: "Budget 2027.pdf" } });
      if (chemin === "/my/library/move") return json({ moved: [DOSSIER.items[1]], failures: [], folder: { id: 50, title: "Academy" } });
      if (chemin === "/my/library/trash") return json({ trashed: (init.body && JSON.parse(String(init.body)).ids) || [] });
      if (chemin === "/my/library/restore") return json({ restored: [] });
      if (chemin === "/my/library/folders/20/archive") return json({ count: 2, archive: { state: "preparing" } }, 202);
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
}

function renderPage() {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/bibliotheque/dossiers/20"] })} />
    </QueryClientProvider>,
  );
}

describe("Bibliothèque : les gestes sur les éléments", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le menu ⋯ renomme un fichier", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions sur Budget.pdf" }));
    const menu = screen.getByRole("menu");
    expect(within(menu).getByRole("menuitem", { name: "Télécharger" })).toHaveAttribute("href", "https://exemple.org/dl/40");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Renommer" }));
    const champ = screen.getByLabelText("Nouveau nom");
    fireEvent.change(champ, { target: { value: "Budget 2027.pdf" } });
    fireEvent.click(screen.getByRole("button", { name: "Renommer" }));
    expect(await screen.findByText("Renommé en « Budget 2027.pdf ».")).toBeInTheDocument();
    expect(appels).toContainEqual({ chemin: "/my/library/items/40", methode: "PATCH", corps: { title: "Budget 2027.pdf" } });
  });

  it("le crayon du titre renomme le dossier ouvert", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Renommer le dossier Gouvernance" }));
    expect(screen.getByText("Renommer « Gouvernance »")).toBeInTheDocument();
    expect(screen.getByLabelText("Nouveau nom")).toHaveValue("Gouvernance");
  });

  it("une sélection se déplace vers un dossier choisi dans l'arbre, jamais dans elle-même", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Choisir PV" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Choisir Budget.pdf" }));
    const barre = screen.getByRole("region", { name: "Sélection" });
    expect(within(barre).getByText("2 éléments choisis")).toBeInTheDocument();
    fireEvent.click(within(barre).getByRole("button", { name: "Déplacer vers…" }));
    const champ = await screen.findByRole("combobox", { name: "Dossier d'arrivée" });
    fireEvent.focus(champ);
    fireEvent.change(champ, { target: { value: "" } });
    const options = screen.getAllByRole("option").map((o) => o.textContent);
    expect(options).toContain("Bibliothèque › Academy");
    expect(options.some((o) => o?.endsWith("› PV"))).toBe(false);
    expect(options.some((o) => o?.endsWith("› Gouvernance"))).toBe(false);
    fireEvent.click(screen.getByRole("option", { name: "Bibliothèque › Academy" }));
    fireEvent.click(within(champ.closest("form")!).getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByText(/1 élément déplacé dans « Academy »/)).toBeInTheDocument();
    expect(appels).toContainEqual({ chemin: "/my/library/move", methode: "POST", corps: { ids: [30, 40], folder_id: 50 } });
  });

  it("« Tout choisir », puis la corbeille, puis « Annuler » qui les ramène", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tout choisir" }));
    expect(screen.getByText("3 éléments choisis")).toBeInTheDocument();
    fireEvent.click(within(screen.getByRole("region", { name: "Sélection" })).getByRole("button", { name: "Corbeille" }));
    expect(await screen.findByText("3 éléments mis à la corbeille.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(appels).toContainEqual({ chemin: "/my/library/restore", methode: "POST", corps: { ids: [30, 40, 41] } }));
    expect(await screen.findByText("Les éléments sont revenus.")).toBeInTheDocument();
  });

  it("« Télécharger » une sélection prépare un zip", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Choisir Budget.pdf" }));
    fireEvent.click(within(screen.getByRole("region", { name: "Sélection" })).getByRole("button", { name: "Télécharger (zip)" }));
    expect(await screen.findByText(/Archive de 2 éléments en préparation/)).toBeInTheDocument();
    expect(appels).toContainEqual({ chemin: "/my/library/folders/20/archive", methode: "POST", corps: { ids: [40] } });
  });

  it("glisser un fichier sur un dossier de l'arbre l'y déplace", async () => {
    const appels = stub();
    renderPage();
    const ligne = (await screen.findByRole("link", { name: /^Budget\.pdf/ })).closest("[draggable=true]")!;
    const donnees: Record<string, string> = {};
    const dataTransfer = {
      types: [] as string[],
      setData: (t: string, v: string) => {
        donnees[t] = v;
        dataTransfer.types.push(t);
      },
      getData: (t: string) => donnees[t],
      effectAllowed: "",
      dropEffect: "",
    };
    fireEvent.dragStart(ligne, { dataTransfer });
    const arbre = await screen.findByRole("navigation", { name: "Dossiers de la Bibliothèque" });
    const academy = within(arbre).getByRole("link", { name: /Academy/ });
    expect(fireEvent.dragOver(academy, { dataTransfer })).toBe(false);
    fireEvent.drop(academy, { dataTransfer });
    await waitFor(() => expect(appels).toContainEqual({ chemin: "/my/library/move", methode: "POST", corps: { ids: [40], folder_id: 50 } }));
  });
});
