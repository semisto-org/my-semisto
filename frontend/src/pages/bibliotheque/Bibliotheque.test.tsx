import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { repondreSommaireVide } from "../../test/sommaireVide";
import type { DossierBibliotheque } from "../../api/bibliotheque";
import { RangerDansLaBibliotheque } from "../projet/RangerDansLaBibliotheque";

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

const DOSSIER: DossierBibliotheque = {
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

const GROUPES = [
  { id: 5, name: "Comité", members_count: 4, member: true },
  { id: 6, name: "Pépinière", members_count: 2, member: false },
];

const ARBRE = [
  { id: 10, title: "Bibliothèque", path: [], root: true, restricted: false },
  { id: 20, title: "Gouvernance", path: ["Bibliothèque"], root: false, restricted: false },
  { id: 21, title: "PV", path: ["Bibliothèque", "Gouvernance"], root: false, restricted: false },
];

type Appel = { url: string; method: string; body?: Record<string, unknown> };

function stub(dossier: DossierBibliotheque = DOSSIER, refus: Record<string, string> = {}) {
  const appels: Appel[] = [];
  const etat = structuredClone(dossier);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      const body = init.body ? JSON.parse(init.body as string) : undefined;
      appels.push({ url, method, body });
      const json = (corps: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status }));
      if (url.endsWith("/me")) return json(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const chemin = url.replace(/^.*\/api\/v1/, "");
      const code = refus[`${method} ${chemin}`];
      if (code) return json({ error: { code } }, 422);
      if (chemin === "/my/library/groups") return json({ groups: GROUPES });
      if (chemin === "/my/library/folders") return json({ folders: ARBRE });
      if (method === "PATCH" && chemin === `/my/bibliotheque/dossiers/${etat.id}`) {
        etat.groups = GROUPES.filter((g) => (body.group_ids as number[]).includes(g.id)).map((g) => ({ id: g.id, name: g.name }));
        return json({ bibliotheque: etat });
      }
      if (chemin === `/my/bibliotheque/dossiers/${etat.id}`) return json({ bibliotheque: structuredClone(etat) });
      if (method === "POST" && chemin === "/my/bibliotheque/importer")
        return json({ item: { id: body.recording_id, title: "Élément", type: "document", created_at: "", updated_at: "" } });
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

describe("Accès d'un dossier de la Bibliothèque", () => {
  it("dit qui voit le dossier, puis le réserve à un groupe", async () => {
    const appels = stub();
    renderPage("/bibliotheque/dossiers/20");
    expect(await screen.findByText(/tous les membres actifs du collectif/)).toBeInTheDocument();

    await userEvent.click(screen.getByRole("button", { name: "Modifier les accès" }));
    await userEvent.click(screen.getByRole("radio", { name: /Seulement certains groupes/ }));
    await userEvent.click(await screen.findByRole("checkbox", { name: /Comité/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer les accès" }));

    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ group_ids: [5] }));
    expect(await screen.findByText(/réservé aux membres de « Comité »/)).toBeInTheDocument();
  });

  it("refuse de réserver le dossier à des groupes dont je ne fais pas partie", async () => {
    const appels = stub();
    renderPage("/bibliotheque/dossiers/20");
    await userEvent.click(await screen.findByRole("button", { name: "Modifier les accès" }));
    await userEvent.click(screen.getByRole("radio", { name: /Seulement certains groupes/ }));
    await userEvent.click(await screen.findByRole("checkbox", { name: /Pépinière/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer les accès" }));

    expect(await screen.findByRole("alert")).toHaveTextContent("tu perdrais toi-même l'accès");
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);
  });

  it("rouvre un dossier restreint à tout le collectif", async () => {
    const appels = stub({ ...DOSSIER, groups: [{ id: 5, name: "Comité" }] });
    renderPage("/bibliotheque/dossiers/20");
    expect(await screen.findByText(/réservé aux membres de « Comité »/)).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: "Modifier les accès" }));
    await userEvent.click(screen.getByRole("radio", { name: /Tous les membres actifs/ }));
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer les accès" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")?.body).toEqual({ group_ids: [] }));
  });

  it("un sous-dossier nomme le parent qui le restreint", async () => {
    stub({ ...DOSSIER, inherited_restriction: { folder: { id: 15, title: "Bureau" }, groups: [{ id: 5, name: "Comité" }] } });
    renderPage("/bibliotheque/dossiers/20");
    expect(await screen.findByText(/comme son dossier parent/)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Bureau" })).toHaveAttribute("href", "/bibliotheque/dossiers/15");
  });

  it("la racine n'a pas de réglage d'accès", async () => {
    stub({ ...DOSSIER, id: 10, root: true, title: "Bibliothèque", breadcrumb: [{ id: 10, title: "Bibliothèque" }] });
    renderPage("/bibliotheque/dossiers/10");
    expect(await screen.findByRole("heading", { name: "Bibliothèque" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Modifier les accès" })).toBeNull();
  });
});

describe("Ranger dans la Bibliothèque", () => {
  it("propose tout l'arbre par son chemin et range chaque élément choisi", async () => {
    const appels = stub();
    const fini = vi.fn();
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RangerDansLaBibliotheque ids={[301, 302]} nom="les 2 éléments sélectionnés" onFini={fini} onAnnuler={() => {}} />
      </QueryClientProvider>,
    );
    const champ = await screen.findByRole("combobox", { name: "Dossier de la Bibliothèque" });
    await userEvent.click(champ);
    await userEvent.click(await screen.findByRole("option", { name: "Bibliothèque › Gouvernance › PV" }));
    await userEvent.click(screen.getByRole("button", { name: "Ranger dans la Bibliothèque" }));

    await waitFor(() => expect(fini).toHaveBeenCalled());
    const imports = appels.filter((a) => a.url.endsWith("/my/bibliotheque/importer")).map((a) => a.body);
    expect(imports).toEqual([
      { recording_id: 301, parent_id: 21 },
      { recording_id: 302, parent_id: 21 },
    ]);
    expect(fini.mock.calls[0]![1]).toEqual({ id: 21, chemin: "Bibliothèque › Gouvernance › PV" });
  });

  it("sans dossier choisi, le dit et n'envoie rien", async () => {
    const appels = stub();
    render(
      <QueryClientProvider client={makeQueryClient()}>
        <RangerDansLaBibliotheque ids={[301]} nom="ce document" onFini={() => {}} onAnnuler={() => {}} />
      </QueryClientProvider>,
    );
    await screen.findByRole("combobox", { name: "Dossier de la Bibliothèque" });
    await userEvent.click(screen.getByRole("button", { name: "Ranger dans la Bibliothèque" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Choisis le dossier");
    expect(appels.some((a) => a.url.endsWith("/importer"))).toBe(false);
  });
});
