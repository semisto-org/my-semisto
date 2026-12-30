import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { Projet } from "../api/myProjects";
import type { PageDuDossier } from "../api/projectFolders";
import { repondreSommaireVide } from "../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const maintenant = new Date().toISOString();

const projet = (id: number, name: string, extra: Partial<Projet> = {}): Projet => ({
  id, name, hub_id: 2, folder_id: null, kind: "Standard", kind_key: "circle", featured: false, ouvert: false, pole: null, resume: null, archived: false, hq: false,
  member: true, starred: false, read_only: false, membres: [{ id: 2, name: "Julie" }], membres_total: 1,
  derniere_activite: maintenant, nouveau: false, ...extra,
});

const PAGE: PageDuDossier = {
  dossier: { id: 12, hub_id: 2, name: "Vergers", icon: "🍎", color: "#6d7a00", projets_total: 2 },
  hub: { id: 2, name: "Semisto Catalunya" },
  projets: [projet(1, "Verger des Sources"), projet(2, "Haie fruitière", { member: false, read_only: true })],
  activite: [
    { id: 90, acteur: "Julie Exemple", texte: "a mis à jour le document « Plan de plantation »", contexte: "Verger des Sources", le: maintenant, lien: { app: "/projects/1/documents/document/5" } },
    { id: 91, acteur: "Tom Exemple", texte: "a modifié le projet", contexte: "Haie fruitière", le: maintenant, lien: { v1: "/ouvrir/recording/9" } },
  ],
  archives_total: 3,
};

type Appel = { url: string; method: string; hub: string | null; body: unknown };

function stub({ page = PAGE, statut = 200, ecriture = 200 }: { page?: PageDuDossier; statut?: number; ecriture?: number } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      appels.push({ url, method, hub: headers["X-Hub-Id"] ?? null, body: init.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(ME);
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.endsWith("/my/folders/12")) return statut === 200 ? ok({ my_folder: page }) : ok({ error: { code: "not_found" } }, statut);
      if (url.endsWith("/folders/12") && (method === "PATCH" || method === "DELETE")) {
        if (ecriture !== 200) return ok({ error: { code: "invalid" } }, ecriture);
        return method === "DELETE" ? Promise.resolve(new Response(null, { status: 204 })) : ok({ folder: { id: 12 } });
      }
      if (url.includes("/star")) return ok({});
      if (url.includes("/my/projects")) return ok({ my_projects: { vue: "miens", hubs: [], projets: [] } });
      if (url.endsWith("/my/folders")) return ok({ my_folders: { dossiers: [] } });
      return ok({ error: { code: "not_found" } }, 404);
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

describe("Dossier de projets", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la page : le fil nomme le dossier, ses projets, la porte des archivés, l'activité du dossier ; le hub de l'adresse part en en-tête", async () => {
    const appels = stub();
    renderPage("/projects/folders/12?hub=2");
    expect(await screen.findByRole("heading", { level: 1, name: "Vergers" })).toBeInTheDocument();
    expect(appels.find((a) => a.url.endsWith("/my/folders/12"))?.hub).toBe("2");
    expect(screen.getByTestId("dossier-courant")).toHaveTextContent("Vergers");
    expect(within(screen.getByRole("navigation", { name: "Fil d'Ariane" })).getByRole("link", { name: /Projets/ })).toHaveAttribute("href", "/projects");
    expect(screen.getByText("2 projets · Semisto Catalunya")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Verger des Sources" })).toHaveAttribute("href", "/projects/1");
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.getByTestId("folder-archived-link")).toHaveTextContent("Voir les projets archivés (3)");
    expect(screen.getByTestId("folder-archived-link")).toHaveAttribute("href", "/projects/archives?dossier=12&hub=2");

    const activite = within(screen.getByRole("complementary", { name: "Activité du dossier" }));
    expect(activite.getByRole("link", { name: /Julie Exemple a mis à jour le document « Plan de plantation »/ })).toHaveAttribute("href", "/projects/1/documents/document/5");
    expect(activite.getByRole("link", { name: /Tom Exemple a modifié le projet/ })).toHaveAttribute("href", "/ouvrir/recording/9");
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
    const appels = stub();
    renderPage("/projects/folders/12?hub=2");
    const bouton = await screen.findByRole("button", { name: "Renommer" });
    fireEvent.click(bouton);
    const formulaire = screen.getByRole("form", { name: "Renommer le dossier" });
    const nom = within(formulaire).getByRole("textbox", { name: "Nom du dossier" });
    await waitFor(() => expect(document.activeElement).toBe(nom));
    expect(nom).toHaveValue("Vergers");

    // Un nom vidé : refus sur le champ, rien ne part.
    fireEvent.change(nom, { target: { value: "  " } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    expect(await within(formulaire).findByRole("alert")).toHaveTextContent("Donne un nom au dossier.");
    expect(nom).toHaveAttribute("aria-invalid", "true");
    expect(document.activeElement).toBe(nom);
    expect(appels.some((a) => a.method === "PATCH")).toBe(false);

    fireEvent.change(nom, { target: { value: "Vergers et haies" } });
    fireEvent.change(within(formulaire).getByLabelText("Couleur"), { target: { value: "#aa2200" } });
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Icône du dossier (emoji)" }), { target: { value: "🌳" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH")).toMatchObject({ url: "/api/v1/folders/12", hub: "2", body: { name: "Vergers et haies", color: "#aa2200", icon: "🌳" } }));
    await waitFor(() => expect(screen.queryByRole("form", { name: "Renommer le dossier" })).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Renommer" })));
    await waitFor(() => expect(screen.getAllByRole("status").some((s) => s.textContent === "Dossier mis à jour.")).toBe(true));
  });

  it("renommer refusé par le serveur : la saisie est gardée, le refus est sur le champ", async () => {
    stub({ ecriture: 422 });
    renderPage("/projects/folders/12?hub=2");
    fireEvent.click(await screen.findByRole("button", { name: "Renommer" }));
    const formulaire = screen.getByRole("form", { name: "Renommer le dossier" });
    const nom = within(formulaire).getByRole("textbox", { name: "Nom du dossier" });
    fireEvent.change(nom, { target: { value: "Autre nom" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    expect(await within(formulaire).findByRole("alert")).toHaveTextContent("vérifie le nom et l'icône");
    expect(nom).toHaveValue("Autre nom");
  });

  it("supprimer demande confirmation : Annuler ne supprime rien et rend le focus ; confirmer supprime et revient aux projets, annoncé", async () => {
    const appels = stub();
    const router = renderPage("/projects/folders/12?hub=2");
    const supprimer = await screen.findByRole("button", { name: "Supprimer" });
    fireEvent.click(supprimer);
    const confirmation = screen.getByRole("group", { name: "Supprimer le dossier" });
    expect(within(confirmation).getByText("Supprimer ce dossier ? Ses projets ne seront pas supprimés, juste déclassés.")).toBeInTheDocument();
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(within(confirmation).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Supprimer" })));
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);

    fireEvent.click(screen.getByRole("button", { name: "Supprimer" }));
    fireEvent.click(within(screen.getByRole("group", { name: "Supprimer le dossier" })).getByRole("button", { name: "Supprimer le dossier" }));
    await waitFor(() => expect(appels.find((a) => a.method === "DELETE")).toMatchObject({ url: "/api/v1/folders/12", hub: "2" }));
    await waitFor(() => expect(router.state.location.pathname).toBe("/projects"));
    // La page du dossier supprimé n'est pas relue (elle répondrait 404) : retirée du cache avant l'invalidation.
    expect(appels.filter((a) => a.method === "GET" && a.url.endsWith("/my/folders/12"))).toHaveLength(1);
  });

  it("épingler un projet du dossier part avec le hub du projet", async () => {
    const appels = stub();
    renderPage("/projects/folders/12?hub=2");
    fireEvent.click(await screen.findByRole("button", { name: "Épingler Verger des Sources" }));
    await waitFor(() => expect(appels.find((a) => a.url.includes("/projects/1/star"))).toMatchObject({ method: "PATCH", hub: "2" }));
  });
});
