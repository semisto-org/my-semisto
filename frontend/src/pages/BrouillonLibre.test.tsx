import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import { attendreFocus } from "../test/attentes";

// Pas de user-event dans le dépôt : les gestes sont rejoués par fireEvent.
const userEvent = {
  click: async (el: Element) => void fireEvent.click(el),
  type: async (el: Element, texte: string) => void fireEvent.change(el, { target: { value: (el as HTMLInputElement).value + texte } }),
};

// Fictitious person.
const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};
const LISTE = { my_drafts: { hubs: [{ id: 1, name: "Semisto Wallonie" }], brouillons: [] } };
const PROJETS = {
  my_projects: {
    vue: "miens",
    hubs: [{ id: 1, name: "Semisto Wallonie" }],
    projets: [
      { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, kind: "project", pole: null, resume: null, archived: false, hq: false, member: true, starred: false, read_only: false, membres: [], membres_total: 0, derniere_activite: "2026-12-01T10:00:00Z", nouveau: false },
      { id: 8, name: "Ancien projet", hub_id: 1, kind: "project", pole: null, resume: null, archived: true, hq: false, member: true, starred: false, read_only: false, membres: [], membres_total: 0, derniere_activite: "2026-12-01T10:00:00Z", nouveau: false },
    ],
  },
};
const SGID = '<action-text-attachment sgid="BAhsgid" filename="plan.txt" filesize="4" content-type="text/plain"></action-text-attachment>';
const COMPLET = {
  draft: { id: 12, kind: "message", title: "Idée", body: `<p>À ranger</p>${SGID}`, publish_at: null, scheduled: false, updated_at: null, time_zone: "Europe/Brussels", hub_id: 1, editable_here: true, destination: null },
};

type Call = { url: string; method: string; body: unknown; hub?: string };

function serve(extra: Record<string, [number, unknown]> = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const method = init.method ?? "GET";
      calls.push({ url, method, body: init.body ? JSON.parse(String(init.body)) : null, hub: (init.headers as Record<string, string> | undefined)?.["X-Hub-Id"] });
      const json = (data: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(data), { status }));
      const f = extra[`${method} ${url}`];
      if (f) return json(f[1], f[0]);
      if (url.endsWith("/me")) return json(ME);
      if (url === "/api/v1/my/drafts") return json(LISTE);
      if (url.startsWith("/api/v1/my/projects")) return json(PROJETS);
      if (url === "/api/v1/drafts/12" && method === "GET") return json(COMPLET);
      if (url === "/api/v1/drafts" && method === "POST") return json({ draft: { id: 30 } }, 201);
      if (url === "/api/v1/drafts/12" && method === "PATCH") return json({ draft: { id: 12 } });
      return json({}, 404);
    }),
  );
  return calls;
}

function renderPage(path: string) {
  const router = createMemoryRouter(routes, { initialEntries: [path] });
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

const ecritures = (calls: Call[]) => calls.filter((c) => c.method !== "GET");

describe("Nouveau brouillon (sans destination)", () => {
  it("écrit un titre et un texte, les enregistre sans destination et revient à la liste", async () => {
    const calls = serve();
    const router = renderPage("/brouillons/nouveau");
    await screen.findByTestId("brouillon-libre");
    await attendreFocus("heading", { level: 1, name: "Nouveau brouillon" });
    const titre = screen.getByLabelText("Titre");
    await userEvent.type(titre, "Idée de formation");
    const zone = screen.getByRole("textbox", { name: "Texte du brouillon" });
    zone.innerHTML = "<p>Un parcours sur les haies</p>";
    fireEvent.input(zone);
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(ecritures(calls)).toHaveLength(1));
    expect(ecritures(calls)[0]).toEqual({ url: "/api/v1/drafts", method: "POST", hub: "1", body: { title: "Idée de formation", body: "<p>Un parcours sur les haies</p>" } });
    await waitFor(() => expect(router.state.location.pathname).toBe("/brouillons"));
  });

  it("un texte vide est refusé sur son champ, sans écriture", async () => {
    const calls = serve();
    renderPage("/brouillons/nouveau");
    await screen.findByTestId("brouillon-libre");
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Écris ton brouillon avant de l'enregistrer.");
    expect(screen.getByRole("textbox", { name: "Texte du brouillon" })).toHaveAttribute("aria-invalid", "true");
    expect(ecritures(calls)).toEqual([]);
  });
});

describe("Reprendre un brouillon sans destination", () => {
  it("rouvre son texte avec le fichier joint, le corrige, et propose un projet où le publier", async () => {
    const calls = serve();
    const router = renderPage("/brouillons/12?hub=1");
    await screen.findByTestId("brouillon-libre");
    expect(screen.getByRole("heading", { level: 1, name: "Reprendre le brouillon" })).toBeInTheDocument();
    const zone = await screen.findByRole("textbox", { name: "Texte du brouillon" });
    expect(zone).toHaveTextContent("À ranger");
    expect(screen.getByText("plan.txt (4 octets)")).toBeInTheDocument();
    expect(calls.find((c) => c.url === "/api/v1/drafts/12")).toBeTruthy();

    await userEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(ecritures(calls)).toHaveLength(1));
    // Le fichier déjà joint repart par son sgid, rien d'autre.
    expect(ecritures(calls)[0]).toMatchObject({ url: "/api/v1/drafts/12", method: "PATCH" });
    expect(String((ecritures(calls)[0]!.body as { body: string }).body)).toContain('sgid="BAhsgid"');
    await waitFor(() => expect(router.state.location.pathname).toBe("/brouillons"));
  });

  it("le projet de destination se cherche (archivés écartés) et rouvre le brouillon dans son composeur", async () => {
    serve();
    const router = renderPage("/brouillons/12?hub=1");
    await screen.findByRole("textbox", { name: "Texte du brouillon" });
    const champ = await screen.findByRole("combobox", { name: "Projet de destination" });
    await userEvent.click(champ);
    expect(screen.queryByRole("option", { name: "Ancien projet" })).toBeNull();
    await userEvent.click(await screen.findByRole("option", { name: "Forêt comestible d'Erpent" }));
    await userEvent.click(screen.getByRole("button", { name: "Reprendre dans ce projet" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projets/7/messages/nouveau"));
    expect(router.state.location.search).toBe("?brouillon=12");
  });

  it("un brouillon disparu le dit", async () => {
    serve({ "GET /api/v1/drafts/12": [404, { error: { code: "not_found" } }] });
    renderPage("/brouillons/12?hub=1");
    expect(await screen.findByTestId("brouillon-introuvable")).toHaveTextContent("introuvable");
  });

  it("sans ?hub=, une personne de deux hubs lit le brouillon dans SON hub et l'enregistre dedans", async () => {
    const deux = [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Bruxelles" }];
    const ligne = { id: 12, kind: "message", title: "Idée", hub_id: 2, v2: true, url: "/brouillons/12?hub=2", destination: null };
    const calls = serve({
      "GET /api/v1/my/drafts": [200, { my_drafts: { hubs: deux, brouillons: [ligne] } }],
      "GET /api/v1/drafts/12": [200, { draft: { ...COMPLET.draft, hub_id: 2 } }],
      "PATCH /api/v1/drafts/12": [200, { draft: { id: 12 } }],
    });
    renderPage("/brouillons/12");
    await screen.findByRole("textbox", { name: "Texte du brouillon" });
    expect(calls.find((c) => c.url === "/api/v1/drafts/12" && c.method === "GET")?.hub).toBe("2");
    expect(screen.queryByRole("combobox", { name: "Hub du brouillon" })).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "Enregistrer le brouillon" }));
    await waitFor(() => expect(ecritures(calls)).toHaveLength(1));
    expect(ecritures(calls)[0]).toMatchObject({ url: "/api/v1/drafts/12", method: "PATCH", hub: "2" });
  });

  it("un nouveau brouillon de deux hubs ne téléverse pas tant que le hub n'est pas choisi", async () => {
    const deux = [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Bruxelles" }];
    serve({ "GET /api/v1/my/drafts": [200, { my_drafts: { hubs: deux, brouillons: [] } }] });
    renderPage("/brouillons/nouveau");
    await screen.findByTestId("brouillon-libre");
    expect(screen.queryByRole("button", { name: "Joindre un fichier" })).toBeNull();
    await userEvent.click(await screen.findByRole("combobox", { name: "Hub du brouillon" }));
    await userEvent.click(await screen.findByRole("option", { name: "Semisto Bruxelles" }));
    expect(await screen.findByRole("button", { name: "Joindre un fichier" })).toBeInTheDocument();
  });

  it("un corps que l'éditeur ne sait pas relire se lit, sans renvoi vers l'ancienne version", async () => {
    const calls = serve({ "GET /api/v1/drafts/12": [200, { draft: { ...COMPLET.draft, body: "<details><p>Texte ancien</p></details>", editable_here: false } }] });
    renderPage("/brouillons/12?hub=1");
    const lecture = await screen.findByTestId("brouillon-lecture");
    expect(lecture).toHaveTextContent("Texte ancien");
    expect(screen.queryByTestId("brouillon-modifier-v1")).toBeNull();
    expect(screen.queryByRole("link", { name: /ancienne/ })).toBeNull();
    expect(screen.queryByRole("textbox", { name: "Texte du brouillon" })).toBeNull();
    expect(ecritures(calls)).toEqual([]);
  });
});
