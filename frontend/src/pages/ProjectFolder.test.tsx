import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Project } from "../api/myProjects";
import type { FolderPage } from "../api/projectFolders";
import { answerEmptyTableOfContents } from "../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const currentNow = new Date().toISOString();

const project = (id: number, name: string, extra: Partial<Project> = {}): Project => ({
  id, name, hub_id: 2, folder_id: null, kind: "Standard", kind_key: "circle", featured: false, ouvert: false, pole: null, resume: null, archived: false, hq: false,
  member: true, starred: false, read_only: false, membres: [{ id: 2, name: "Julie" }], membres_total: 1,
  derniere_activite: currentNow, nouveau: false, ...extra,
});

const PAGE: FolderPage = {
  dossier: { id: 12, hub_id: 2, name: "Vergers", icon: "🍎", color: "#6d7a00", projets_total: 2 },
  hub: { id: 2, name: "Semisto Catalunya" },
  projets: [project(1, "Verger des Sources"), project(2, "Haie fruitière", { member: false, read_only: true })],
  activite: [
    { id: 90, acteur: "Julie Exemple", texte: "a mis à jour le document « Plan de plantation »", contexte: "Verger des Sources", le: currentNow, lien: { app: "/projects/1/documents/document/5" } },
    { id: 91, acteur: "Tom Exemple", texte: "a modifié le projet", contexte: "Haie fruitière", le: currentNow, lien: { v1: "/open/recording/9" } },
  ],
  archives_total: 3,
};

type Call = { url: string; method: string; hub: string | null; body: unknown };

function stub({ page = PAGE, statut: status = 200, ecriture: writing = 200 }: { page?: FolderPage; statut?: number; ecriture?: number } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      calls.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.endsWith("/my/folders/12")) return status === 200 ? ok({ my_folder: page }) : ok({ error: { code: "not_found" } }, status);
      if (url.endsWith("/folders/12") && (method === "PATCH" || method === "DELETE")) {
        if (writing !== 200) return ok({ error: { code: "invalid" } }, writing);
        return method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({ folder: { id: 12 } });
      }
      if (url.includes("/star")) return ok({});
      if (url.includes("/my/projects")) return ok({ my_projects: { vue: "miens", hubs: [], projets: [] } });
      if (url.endsWith("/my/folders")) return ok({ my_folders: { dossiers: [] } });
      return ok({ error: { code: "not_found" } }, 404);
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

describe("Dossier de projets", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la page : le fil nomme le dossier, ses projets, la porte des archivés, l'activité du dossier ; le hub de l'adresse part en en-tête", async () => {
    const calls = stub();
    renderPage("/projects/folders/12?hub=2");
    expect(await screen.findByRole("heading", { level: 1, name: "Vergers" })).toBeInTheDocument();
    expect(calls.find((a) => a.url.endsWith("/my/folders/12"))?.hub).toBe("2");
    expect(screen.getByTestId("dossier-courant")).toHaveTextContent("Vergers");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: /Projets/ })).toHaveAttribute("href", "/projects");
    expect(screen.getByText("2 projets · Semisto Catalunya")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Verger des Sources" })).toHaveAttribute("href", "/projects/1");
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.getByTestId("folder-archived-link")).toHaveTextContent("Voir les projets archivés (3)");
    expect(screen.getByTestId("folder-archived-link")).toHaveAttribute("href", "/projects/archives?folder=12&hub=2");

    const activity = within(screen.getByRole("complementary", { name: "Activité du dossier" }));
    expect(activity.getByRole("link", { name: /Julie Exemple a mis à jour le document « Plan de plantation »/ })).toHaveAttribute("href", "/projects/1/documents/document/5");
    expect(activity.getByRole("link", { name: /Tom Exemple a modifié le projet/ })).toHaveAttribute("href", "/open/recording/9");
  });

  it("un dossier vide, sans archivé ni activité, le dit", async () => {
    stub({ page: { ...PAGE, projets: [], activite: [], archives_total: 0 } });
    renderPage("/projects/folders/12?hub=2");
    expect(await screen.findByText("Dossier vide.")).toBeInTheDocument();
    expect(screen.getByText("Rien de récent pour l'instant.")).toBeInTheDocument();
    expect(screen.queryByTestId("folder-archived-link")).toBeNull();
  });

  it("un dossier d'un autre hub ou inconnu (404) : introuvable, avec la sortie vers les projets", async () => {
    stub({ statut: 404 });
    renderPage("/projects/folders/12?hub=1");
    expect(await screen.findByRole("heading", { level: 1, name: "Dossier introuvable" })).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Voir les projets" })).toHaveAttribute("href", "/projects");
  });

  it("renommer : nom, couleur et icône partent ensemble avec le hub du dossier ; le focus rentre au bouton", async () => {
    const calls = stub();
    renderPage("/projects/folders/12?hub=2");
    const button = await screen.findByRole("button", { name: "Renommer" });
    fireEvent.click(button);
    const form = screen.getByRole("form", { name: "Renommer le dossier" });
    const name = within(form).getByRole("textbox", { name: "Nom du dossier" });
    await waitFor(() => expect(document.activeElement).toBe(name));
    expect(name).toHaveValue("Vergers");

    // Un nom vidé : refus sur le champ, rien ne part.
    fireEvent.change(name, { target: { value: "  " } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("Donne un nom au dossier.");
    expect(name).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(name);
    expect(calls.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(name, { target: { value: "Vergers et haies" } });
    fireEvent.change(within(form).getByLabelText("Couleur"), { target: { value: "#aa2200" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Icône du dossier (emoji)" }), { target: { value: "🌳" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/folders/12", hub: "2", body: { name: "Vergers et haies", color: "#aa2200", icon: "🌳" } }));
    await waitFor(() => expect(screen.queryByRole("form", { name: "Renommer le dossier" })).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Renommer" })));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Dossier mis à jour.")).toBe(true));
  });

  it("renommer refusé par le serveur : la saisie est gardée, le refus est sur le champ", async () => {
    stub({ ecriture: 422 });
    renderPage("/projects/folders/12?hub=2");
    fireEvent.click(await screen.findByRole("button", { name: "Renommer" }));
    const form = screen.getByRole("form", { name: "Renommer le dossier" });
    const name = within(form).getByRole("textbox", { name: "Nom du dossier" });
    fireEvent.change(name, { target: { value: "Autre nom" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("vérifie le nom et l'icône");
    expect(name).toHaveValue("Autre nom");
  });

  it("supprimer demande confirmation : Annuler ne supprime rien et rend le focus ; confirmer supprime et revient aux projets, annoncé", async () => {
    const calls = stub();
    const router = renderPage("/projects/folders/12?hub=2");
    const remove = await screen.findByRole("button", { name: "Supprimer" });
    fireEvent.click(remove);
    const confirmation = screen.getByRole("group", { name: "Supprimer le dossier" });
    expect(within(confirmation).getByText("Supprimer ce dossier ? Ses projets ne seront pas supprimés, juste déclassés.")).toBeInTheDocument();
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(within(confirmation).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Supprimer" })));
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    fireEvent.click(within(screen.getByRole("group", { name: "Supprimer le dossier" })).getByRole("button", { name: "Supprimer le dossier" }));
    await waitFor(() => expect(calls.find((a) => a.method === "DELETE")).toMatchObject({ url: "/api/v1/folders/12", hub: "2" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects"));
    // La page du dossier supprimé n'est pas relue (elle répondrait 404) : retirée du cache avant l'invalidation.
    expect(calls.filter((a) => a.method === "GET" && a.url.endsWith("/my/folders/12"))).toHaveLength(1);
  });

  it("épingler un projet du dossier part avec le hub du projet", async () => {
    const calls = stub();
    renderPage("/projects/folders/12?hub=2");
    fireEvent.click(await screen.findByRole("button", { name: "Épingler Verger des Sources" }));
    await waitFor(() => expect(calls.find((a) => a.url.includes("/projects/1/star"))).toMatchObject({ method: "PATCH", hub: "2" }));
  });
});
