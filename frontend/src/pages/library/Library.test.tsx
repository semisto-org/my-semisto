import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";
import type { LibraryFolder } from "../../api/library";
import { FileInLibrary } from "../project/FileInLibrary";

// Pas de user-event dans le dépôt : les gestes sont rejoués par fireEvent.
const userEvent = { click: async (el: Element) => void fireEvent.click(el) };

// La Bibliothèque : qui voit un dossier (« Modifier les accès ») et le
// rangement d'éléments de projet dans un de ses dossiers.

const ME = {
  me: {
    id: 1,
    name: "Léa Martin",
    first_name: "Léa",
    last_name: "Martin",
    email: "lea@exemple.org",
    kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const FOLDER: LibraryFolder = {
  id: 20,
  title: "Gouvernance",
  root: false,
  writable: true,
  groups: [],
  inherited_restriction: null,
  breadcrumb: [
    { id: 10, title: "Bibliothèque" },
    { id: 20, title: "Gouvernance" },
  ],
  items: [],
};

const GROUPS = [
  { id: 5, name: "Comité", members_count: 4, member: true },
  { id: 6, name: "Pépinière", members_count: 2, member: false },
];

const TREE = [
  { id: 10, title: "Bibliothèque", path: [], root: true, restricted: false },
  { id: 20, title: "Gouvernance", path: ["Bibliothèque"], root: false, restricted: false },
  { id: 21, title: "PV", path: ["Bibliothèque", "Gouvernance"], root: false, restricted: false },
];

type Call = { url: string; method: string; body?: Record<string, unknown> };

function stub(folder: LibraryFolder = FOLDER, refusal: Record<string, string> = {}) {
  const calls: Call[] = [];
  const state = structuredClone(folder);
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
      const path = url.replace(/^.*\/api\/v1/, "");
      const code = refusal[`${method} ${path}`];
      if (code) return json({ error: { code } }, 422);
      if (path === "/my/library/groups") return json({ groups: GROUPS });
      if (path === "/my/library/folders") return json({ folders: TREE });
      if (method === "PATCH" && path === `/my/library/folders/${state.id}`) {
        state.groups = GROUPS.filter((g) => (body.group_ids as number[]).includes(g.id)).map((g) => ({ id: g.id, name: g.name }));
        return json({ bibliotheque: state });
      }
      if (path === `/my/library/folders/${state.id}`) return json({ bibliotheque: structuredClone(state) });
      if (method === "POST" && path === "/my/library/import")
        return json({ item: { id: body.recording_id, title: "Élément", type: "document", created_at: "", updated_at: "" } });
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

describe("Accès d'un dossier de la Bibliothèque", () => {
  it("dit qui voit le dossier, puis le réserve à un groupe", async () => {
    const calls = stub();
    renderPage("/library/folders/20");
    expect(await screen.findByText(/tous les membres actifs du collectif/)).toBeInTheDocument();

    await userEvent.click(screen.getByRole("button", { name: "Modifier les accès" }));
    await userEvent.click(screen.getByRole("radio", { name: /Seulement certains groupes/ }));
    await userEvent.click(await screen.findByRole("checkbox", { name: /Comité/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer les accès" }));

    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ group_ids: [5] }));
    expect(await screen.findByText(/réservé aux membres de « Comité »/)).toBeInTheDocument();
  });

  it("refuse de réserver le dossier à des groupes dont je ne fais pas partie", async () => {
    const calls = stub();
    renderPage("/library/folders/20");
    await userEvent.click(await screen.findByRole("button", { name: "Modifier les accès" }));
    await userEvent.click(screen.getByRole("radio", { name: /Seulement certains groupes/ }));
    await userEvent.click(await screen.findByRole("checkbox", { name: /Pépinière/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer les accès" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("tu perdrais toi-même l'accès");
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("rouvre un dossier restreint à tout le collectif", async () => {
    const calls = stub({ ...FOLDER, groups: [{ id: 5, name: "Comité" }] });
    renderPage("/library/folders/20");
    expect(await screen.findByText(/réservé aux membres de « Comité »/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Modifier les accès" }));
    await userEvent.click(screen.getByRole("radio", { name: /Tous les membres actifs/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer les accès" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")?.body).toEqual({ group_ids: [] }));
  });

  it("un sous-dossier nomme le parent qui le restreint", async () => {
    stub({ ...FOLDER, inherited_restriction: { folder: { id: 15, title: "Bureau" }, groups: [{ id: 5, name: "Comité" }] } });
    renderPage("/library/folders/20");
    expect(await screen.findByText(/comme son dossier parent/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Bureau" })).toHaveAttribute("href", "/library/folders/15");
  });

  it("la racine n'a pas de réglage d'accès", async () => {
    stub({ ...FOLDER, id: 10, root: true, title: "Bibliothèque", breadcrumb: [{ id: 10, title: "Bibliothèque" }] });
    renderPage("/library/folders/10");
    expect(await screen.findByRole("heading", { name: "Bibliothèque" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Modifier les accès" })).toBeNull();
  });
});

describe("Ranger dans la Bibliothèque", () => {
  it("propose tout l'arbre par son chemin et range chaque élément choisi", async () => {
    const calls = stub();
    const finished = vi.fn();
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <FileInLibrary ids={[301, 302]} nom="les 2 éléments sélectionnés" onFinished={finished} onCancel={() => {}} />
      </QueryClientProvider>,
    );
    const field = await screen.findByRole("combobox", { name: "Dossier de la Bibliothèque" });
    await userEvent.click(field);
    await userEvent.click(await screen.findByRole("option", { name: "Bibliothèque › Gouvernance › PV" }));
    await userEvent.click(screen.getByRole("button", { name: "Ranger dans la Bibliothèque" }));

    await waitFor(() => expect(finished).toHaveBeenCalled());
    const imports = calls.filter((a) => a.url.endsWith("/my/library/import")).map((a) => a.body);
    expect(imports).toEqual([
      { recording_id: 301, parent_id: 21 },
      { recording_id: 302, parent_id: 21 },
    ]);
    expect(finished.mock.calls[0]![1]).toEqual({ id: 21, chemin: "Bibliothèque › Gouvernance › PV" });
  });

  it("sans dossier choisi, le dit et n'envoie rien", async () => {
    const calls = stub();
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <FileInLibrary ids={[301]} nom="ce document" onFinished={() => {}} onCancel={() => {}} />
      </QueryClientProvider>,
    );
    await screen.findByRole("combobox", { name: "Dossier de la Bibliothèque" });
    await userEvent.click(screen.getByRole("button", { name: "Ranger dans la Bibliothèque" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis le dossier");
    expect(calls.some((a) => a.url.endsWith("/importer"))).toBe(false);
  });
});
