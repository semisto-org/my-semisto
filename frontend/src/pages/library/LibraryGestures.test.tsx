import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import type { LibraryFolder } from "../../api/library";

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

const FOLDER: LibraryFolder = {
  id: 20, title: "Gouvernance", root: false, writable: true, groups: [], inherited_restriction: null,
  breadcrumb: [{ id: 10, title: "Bibliothèque" }, { id: 20, title: "Gouvernance" }],
  items: [
    { id: 30, title: "PV", type: "vault", created_at: "2026-11-01T10:00:00Z", updated_at: "2026-11-01T10:00:00Z", contents: { folders: 0, files: 2 } },
    { id: 40, title: "Budget.pdf", type: "upload", created_at: "2026-11-16T10:00:00Z", updated_at: "2026-11-16T10:00:00Z", file: { filename: "Budget.pdf", byte_size: 2048, content_type: "application/pdf", download_url: "https://exemple.org/dl/40" } },
    { id: 41, title: "Charte", type: "document", created_at: "2026-11-16T10:00:00Z", updated_at: "2026-11-16T10:00:00Z" },
  ],
};

const TREE = [
  { id: 10, title: "Bibliothèque", path: [], root: true, restricted: false, parent_id: null, files_count: 0 },
  { id: 20, title: "Gouvernance", path: ["Bibliothèque"], root: false, restricted: false, parent_id: 10, files_count: 2 },
  { id: 30, title: "PV", path: ["Bibliothèque", "Gouvernance"], root: false, restricted: false, parent_id: 20, files_count: 2 },
  { id: 50, title: "Academy", path: ["Bibliothèque"], root: false, restricted: false, parent_id: 10, files_count: 0 },
];

type Call = { chemin: string; methode: string; corps: unknown };

function stub() {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const path = url.replace(/^.*\/api\/v1/, "");
      const method = init.method ?? "GET";
      if (method !== "GET") calls.push({ chemin: path, methode: method, corps: JSON.parse(String(init.body ?? "{}")) });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (path === "/my/library/folders") return json({ folders: TREE });
      if (path === "/my/library/folders/20") return json({ bibliotheque: FOLDER });
      if (path === "/my/library/items/40") return json({ item: { ...FOLDER.items[1], title: "Budget 2027.pdf" } });
      if (path === "/my/library/move") return json({ moved: [FOLDER.items[1]], failures: [], folder: { id: 50, title: "Academy" } });
      if (path === "/my/library/trash") return json({ trashed: (init.body && JSON.parse(String(init.body)).ids) || [] });
      if (path === "/my/library/restore") return json({ restored: [] });
      if (path === "/my/library/folders/20/archive") return json({ count: 2, archive: { state: "preparing" } }, 202);
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
}

function renderPage() {
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: ["/library/folders/20"] })} />
    </QueryClientProvider>,
  );
}

describe("Bibliothèque : les gestes sur les éléments", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le menu ⋯ renomme un fichier", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Actions sur Budget.pdf" }));
    const menu = screen.getByRole("menu");
    expect(within(menu).getByRole("menuitem", { name: "Télécharger" })).toHaveAttribute("href", "https://exemple.org/dl/40");
    fireEvent.click(within(menu).getByRole("menuitem", { name: "Renommer" }));
    const field = screen.getByLabelText("Nouveau nom");
    fireEvent.change(field, { target: { value: "Budget 2027.pdf" } });
    fireEvent.click(screen.getByRole("button", { name: "Renommer" }));
    expect(await screen.findByText("Renommé en « Budget 2027.pdf ».")).toBeInTheDocument();
    expect(calls).toContainEqual({ chemin: "/my/library/items/40", methode: "PATCH", corps: { title: "Budget 2027.pdf" } });
  });

  it("le crayon du titre renomme le dossier ouvert", async () => {
    stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Renommer le dossier Gouvernance" }));
    expect(screen.getByText("Renommer « Gouvernance »")).toBeInTheDocument();
    expect(screen.getByLabelText("Nouveau nom")).toHaveValue("Gouvernance");
  });

  it("une sélection se déplace vers un dossier choisi dans l'arbre, jamais dans elle-même", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Choisir PV" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Choisir Budget.pdf" }));
    const bar = screen.getByRole("region", { name: "Sélection" });
    expect(within(bar).getByText("2 éléments choisis")).toBeInTheDocument();
    fireEvent.click(within(bar).getByRole("button", { name: "Déplacer vers…" }));
    const field = await screen.findByRole("combobox", { name: "Dossier d'arrivée" });
    fireEvent.focus(field);
    fireEvent.change(field, { target: { value: "" } });
    const options = screen.getAllByRole("option").map((o) => o.textContent);
    expect(options).toContain("Bibliothèque › Academy");
    expect(options.some((o) => o?.endsWith("› PV"))).toBe(false);
    expect(options.some((o) => o?.endsWith("› Gouvernance"))).toBe(false);
    fireEvent.click(screen.getByRole("option", { name: "Bibliothèque › Academy" }));
    fireEvent.click(within(field.closest("form")!).getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByText(/1 élément déplacé dans « Academy »/)).toBeInTheDocument();
    expect(calls).toContainEqual({ chemin: "/my/library/move", methode: "POST", corps: { ids: [30, 40], folder_id: 50 } });
  });

  it("« Tout choisir », puis la corbeille, puis « Annuler » qui les ramène", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Tout choisir" }));
    expect(screen.getByText("3 éléments choisis")).toBeInTheDocument();
    fireEvent.click(within(screen.getByRole("region", { name: "Sélection" })).getByRole("button", { name: "Corbeille" }));
    expect(await screen.findByText("3 éléments mis à la corbeille.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(calls).toContainEqual({ chemin: "/my/library/restore", methode: "POST", corps: { ids: [30, 40, 41] } }));
    expect(await screen.findByText("Les éléments sont revenus.")).toBeInTheDocument();
  });

  it("« Télécharger » une sélection prépare un zip", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("checkbox", { name: "Choisir Budget.pdf" }));
    fireEvent.click(within(screen.getByRole("region", { name: "Sélection" })).getByRole("button", { name: "Télécharger (zip)" }));
    expect(await screen.findByText(/Archive de 2 éléments en préparation/)).toBeInTheDocument();
    expect(calls).toContainEqual({ chemin: "/my/library/folders/20/archive", methode: "POST", corps: { ids: [40] } });
  });

  it("glisser un fichier sur un dossier de l'arbre l'y déplace", async () => {
    const calls = stub();
    renderPage();
    const row = (await screen.findByRole("link", { name: /^Budget\.pdf/ })).closest("[draggable=true]")!;
    const data: Record<string, string> = {};
    const dataTransfer = {
      types: [] as string[],
      setData: (t: string, v: string) => {
        data[t] = v;
        dataTransfer.types.push(t);
      },
      getData: (t: string) => data[t],
      effectAllowed: "",
      dropEffect: "",
    };
    fireEvent.dragStart(row, { dataTransfer });
    const tree = await screen.findByRole("navigation", { name: "Dossiers de la Bibliothèque" });
    const academy = within(tree).getByRole("link", { name: /Academy/ });
    expect(fireEvent.dragOver(academy, { dataTransfer })).toBe(false);
    fireEvent.drop(academy, { dataTransfer });
    await waitFor(() => expect(calls).toContainEqual({ chemin: "/my/library/move", methode: "POST", corps: { ids: [40], folder_id: 50 } }));
  });
});
