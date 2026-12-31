import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { DocumentComposer } from "../../api/projectDocument";
import type { Destinations } from "../../api/projectFolder";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [
      { id: 1, name: "Semisto Wallonie", role: "member", default: true },
      { id: 3, name: "Semisto Catalunya", role: "member", default: false },
    ],
    grants: [],
  },
};

const COMPOSER: DocumentComposer = {
  project: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 3 },
  vault: { id: 101, title: "Plans" },
  subscribers: [],
  people: [],
};

const DESTINATIONS: Destinations = {
  folder: { id: 102, title: "Archives", parent_id: 101 },
  destinations: [
    { id: 100, title: "Docs & fichiers", higher: true },
    { id: 103, title: "Photos", higher: false },
  ],
};

type Call = { url: string; method: string; body?: Record<string, unknown> };

function stub({ destinations = DESTINATIONS, refusal: refusal }: { destinations?: Destinations | { status: number; code: string }; refusal?: string } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      calls.push({ url, method, body });
      const json = (body: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(body), { status }));
      if (url.endsWith("/me")) return json(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (method !== "GET" && refusal) return json({ error: { code: refusal } }, 422);
      if (url.includes("/documents/new")) return json({ document_composer: COMPOSER });
      if (url.endsWith("/folders/102/destinations"))
        return "code" in destinations ? json({ error: { code: destinations.code } }, destinations.status) : json(destinations);
      if (method === "POST" && url.endsWith("/my/projects/7/folders")) return json({ folder: { id: 110, title: body.title } }, 201);
      if (method === "PATCH" && url.endsWith("/folders/102")) return json({ folder: { id: 102, title: body.title, parent_id: 101 } });
      if (method === "PATCH" && url.endsWith("/folders/102/move")) return json({ folder: { id: 102, title: "Archives", parent_id: body.target_id } });
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return calls;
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

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Nouveau dossier", () => {
  it("un nom est exigé ; créé dans le dossier, retour au dossier avec l'annonce", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/documents/folders/new?folder=101");
    const h1 = await screen.findByRole("heading", { level: 1, name: "Nouveau dossier" });
    await waitFor(() => expect(h1).toHaveFocus());
    const name = await screen.findByRole("textbox", { name: "Nom du dossier" });
    fireEvent.click(screen.getByRole("button", { name: "Créer le dossier" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Donne un nom au dossier.");
    expect(name).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(name).toHaveFocus());

    fireEvent.change(name, { target: { value: "Relevés" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le dossier" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/documents/101"));
    expect(router.state.location.state).toMatchObject({ announcement: "Dossier créé." });
    expect(calls.find((a) => a.method === "POST")?.body).toEqual({ vault_id: 101, title: "Relevés" });
  });
});

describe("Nouveau dossier ouvert depuis Academy › Documents", () => {
  it("`return_to=academy` : l'enregistrement et « Annuler » ramènent dans la lentille", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/documents/folders/new?folder=101&return_to=academy");
    const name = await screen.findByRole("textbox", { name: "Nom du dossier" });
    expect(screen.getByRole("link", { name: "Annuler" })).toHaveAttribute("href", "/academy/documents/101");
    fireEvent.change(name, { target: { value: "Relevés" } });
    fireEvent.click(screen.getByRole("button", { name: "Créer le dossier" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/academy/documents/101"));
    expect(calls.find((a) => a.method === "POST")?.body).toEqual({ vault_id: 101, title: "Relevés" });
  });
});

describe("Modifier un dossier", () => {
  it("renommer : le nom de départ, puis retour au dossier avec l'annonce", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/documents/folder/102/edit");
    const name = await screen.findByRole("textbox", { name: "Nom du dossier" });
    expect(name).toHaveValue("Archives");
    fireEvent.change(name, { target: { value: "Archives 2025" } });
    fireEvent.click(screen.getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/documents/102"));
    expect(router.state.location.state).toMatchObject({ announcement: "Dossier renommé." });
    expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ title: "Archives 2025" });
  });

  it("déplacer : un choix est exigé ; le dossier du dessus est nommé comme tel", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/documents/folder/102/edit");
    const group = await screen.findByRole("group", { name: "Déplacer « Archives » dans" });
    expect(screen.getByRole("radio", { name: "Docs & fichiers (un cran plus haut)" })).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis où ranger ce dossier.");
    expect(group).toHaveAttribute("aria-invalid", "true");
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Docs & fichiers (un cran plus haut)"));
    expect(document.activeElement).toHaveRole("radio");

    fireEvent.click(screen.getByRole("radio", { name: "Photos" }));
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects/7/documents/102"));
    expect(router.state.location.state).toMatchObject({ announcement: "Dossier déplacé dans « Photos »." });
    expect(calls.find((a) => a.url.endsWith("/move"))?.body).toEqual({ target_id: 103 });
  });

  it("un refus du serveur s'annonce", async () => {
    stub({ refusal: "invalid_destination" });
    renderPage("/projects/7/documents/folder/102/edit");
    fireEvent.click(await screen.findByRole("radio", { name: "Photos" }));
    fireEvent.click(screen.getByRole("button", { name: "Déplacer" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Ce dossier ne peut pas aller là.");
  });

  it("la racine ou un lecteur : rien à modifier, le titre le dit", async () => {
    stub({ destinations: { status: 422, code: "root_folder" } });
    renderPage("/projects/7/documents/folder/102/edit");
    expect(await screen.findByText(/racine des documents/)).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 1, name: "Écriture impossible" })).toBeInTheDocument();
    cleanup();
    stub({ destinations: { status: 403, code: "read_only_project" } });
    renderPage("/projects/7/documents/folder/102/edit");
    expect(await screen.findByText(/sans pouvoir y écrire/)).toBeInTheDocument();
  });
});
