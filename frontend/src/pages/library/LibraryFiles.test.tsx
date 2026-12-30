import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";

// L'envoi direct passe par XMLHttpRequest : seul son résultat compte ici.
vi.mock("../../api/directUpload", async (original) => ({
  ...(await original<typeof import("../../api/directUpload")>()),
  sendFile: vi.fn((f: File) => (f.name === "casse.pdf" ? Promise.reject(new Error("réseau")) : Promise.resolve(`signe-${f.name}`))),
}));

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const ROOT = { id: 70, title: "Bibliothèque", root: true, writable: true, groups: [], breadcrumb: [{ id: 70, title: "Bibliothèque" }], items: [{ id: 71, title: "Modèles", type: "vault", created_at: "2026-12-01T10:00:00Z", updated_at: "2026-12-01T10:00:00Z" }] };
const FOLDER = { ...ROOT, id: 71, title: "Modèles", root: false, items: [], breadcrumb: [...ROOT.breadcrumb, { id: 71, title: "Modèles" }] };

function renderPage(entry: string) {
  const set: { parent_id: number; signed_ids: string[] }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      if (url.endsWith("/my/library/uploads")) {
        const body = JSON.parse(String(init.body));
        set.push(body);
        return Promise.resolve(new Response(JSON.stringify({ uploads: body.signed_ids.map((_: string, id: number) => ({ id })), failures: [] }), { status: 201 }));
      }
      const body = url.endsWith("/me") ? ME : url.endsWith("/my/library") ? { bibliotheque: ROOT } : url.endsWith("/folders/71") ? { bibliotheque: FOLDER } : null;
      return Promise.resolve(new Response(JSON.stringify(body ?? {}), { status: body ? 200 : 404 }));
    }),
  );
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={createMemoryRouter(routes, { initialEntries: [entry] })} />
    </QueryClientProvider>,
  );
  return set;
}

describe("Bibliothèque : l'en-tête", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("à la racine : le titre seul, sans fil d'Ariane ni surtitre", async () => {
    renderPage("/library");
    expect(await screen.findByRole("heading", { level: 1, name: "Bibliothèque" })).toBeInTheDocument();
    expect(screen.queryByRole("navigation", { name: "Fil d'Ariane" })).toBeNull();
    expect(within(screen.getByRole("main")).getAllByText("Bibliothèque")).toHaveLength(1);
  });

  it("dans un dossier : le fil d'Ariane ramène à la racine", async () => {
    renderPage("/library/folders/71");
    expect(await screen.findByRole("heading", { level: 1, name: "Modèles" })).toBeInTheDocument();
    const thread = screen.getByRole("navigation", { name: "Fil d'Ariane" });
    expect(within(thread).getByRole("link", { name: "Bibliothèque" })).toHaveAttribute("href", "/library");
  });
});

describe("Bibliothèque : glisser des fichiers depuis l'ordinateur", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const transfer = (names: string[], folders: string[] = []) => ({
    types: ["Files"],
    files: [...names, ...folders].map((n) => new File(["x"], n)),
    items: folders.map((name) => ({ webkitGetAsEntry: () => ({ isDirectory: true, name }) })),
    dropEffect: "",
  });

  it("n'importe où sur la page : plusieurs fichiers arrivent dans le dossier ouvert", async () => {
    const set = renderPage("/library");
    const title = await screen.findByRole("heading", { level: 1, name: "Bibliothèque" });
    const dataTransfer = transfer(["plan.pdf", "photo.jpg"]);
    // `false` : le geste est pris, le navigateur n'ouvre pas le fichier.
    expect(fireEvent.dragOver(title, { dataTransfer })).toBe(false);
    expect(screen.getByText("Dépose pour envoyer dans « Bibliothèque »")).toBeInTheDocument();
    expect(fireEvent.drop(title, { dataTransfer })).toBe(false);
    expect(screen.queryByText(/Dépose pour envoyer/)).toBeNull();
    expect(await screen.findByText("2 fichiers ajoutés dans « Bibliothèque ».")).toBeInTheDocument();
    expect(set).toEqual([{ parent_id: 70, signed_ids: ["signe-plan.pdf", "signe-photo.jpg"] }]);
  });

  it("sur la carte d'un dossier : le fichier va dans ce dossier", async () => {
    const set = renderPage("/library");
    const card = await screen.findByRole("link", { name: /Modèles/ });
    const dataTransfer = transfer(["plan.pdf"]);
    fireEvent.dragOver(card, { dataTransfer });
    expect(screen.getByText("Dépose pour envoyer dans « Modèles »")).toBeInTheDocument();
    fireEvent.drop(card, { dataTransfer });
    expect(await screen.findByText("1 fichier ajouté dans « Modèles ».")).toBeInTheDocument();
    expect(set).toEqual([{ parent_id: 71, signed_ids: ["signe-plan.pdf"] }]);
  });

  it("un échec ou un dossier de l'ordinateur est nommé, le reste arrive", async () => {
    const set = renderPage("/library");
    const title = await screen.findByRole("heading", { level: 1, name: "Bibliothèque" });
    fireEvent.drop(title, { dataTransfer: transfer(["plan.pdf", "casse.pdf"], ["Photos"]) });
    await waitFor(() => expect(screen.getByRole("alert")).toHaveTextContent(/Photos \(un dossier ne s'envoie pas.*casse\.pdf \(envoi interrompu/));
    expect(set).toEqual([{ parent_id: 70, signed_ids: ["signe-plan.pdf"] }]);
  });

  it("un glisser sans fichier (un lien de la page) n'est pas pris", async () => {
    renderPage("/library");
    const title = await screen.findByRole("heading", { level: 1, name: "Bibliothèque" });
    expect(fireEvent.dragOver(title, { dataTransfer: { types: ["text/uri-list"], files: [] } })).toBe(true);
    expect(screen.queryByText(/Dépose pour envoyer/)).toBeNull();
  });
});
