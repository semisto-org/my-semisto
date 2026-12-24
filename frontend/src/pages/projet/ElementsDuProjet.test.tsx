import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { attendreFocus } from "../../test/attentes";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const PROJET = { id: 7, name: "Verger des Sources", hub_id: 3 };

type Appel = { url: string; method: string; hub: string | null };

function stub(corps: Record<string, unknown>, refus: Record<string, number> = {}, codeRefus = "read_only_project") {
  const appels: Appel[] = [];
  let etat = structuredClone(corps) as Record<string, any>;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      const method = init.method ?? "GET";
      appels.push({ url, method, hub: headers["X-Hub-Id"] ?? null });
      const json = (c: unknown, status = 200) => Promise.resolve(new Response(JSON.stringify(c), { status }));
      const chemin = url.replace(/^.*\/api\/v1/, "");
      if (url.endsWith("/me")) return json(ME);
      if (refus[`${method} ${chemin}`]) return json({ error: { code: codeRefus } }, refus[`${method} ${chemin}`]);
      if (method === "POST" && /\/recordings\/(\d+)\/restore$/.test(url)) {
        const id = Number(url.match(/recordings\/(\d+)\/restore/)![1]);
        for (const cle of ["project_trash", "project_archived"]) {
          if (etat[cle]) etat = { ...etat, [cle]: { ...etat[cle], elements: etat[cle].elements.filter((e: { id: number }) => e.id !== id) } };
        }
        return json({ id });
      }
      if (method === "PATCH" && /\/projects\/(\d+)$/.test(url)) {
        const id = Number(url.match(/projects\/(\d+)$/)![1]);
        etat = { ...etat, project_archives: { ...etat.project_archives, archives: etat.project_archives.archives.filter((p: { id: number }) => p.id !== id) } };
        return json({ id });
      }
      for (const [cle, valeur] of Object.entries(etat)) {
        const route = { project_trash: "/my/projects/7/trash", project_archived: "/my/projects/7/archived", project_archives: "/my/project_archives" }[cle];
        if (route && chemin.startsWith(route)) return json({ [cle]: valeur });
      }
      return json({ error: { code: "not_found" } }, 404);
    }),
  );
  return appels;
}

function renderPage(chemin: string) {
  const router = createMemoryRouter(routes, { initialEntries: [chemin] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Corbeille du projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const CORBEILLE = {
    project_trash: {
      projet: PROJET,
      retention_jours: 30,
      tronque: false,
      elements: [
        { id: 11, title: "Plan de plantation", kind: "Message", trashed_at: "2026-12-01T10:00:00Z", kept: null },
        { id: 12, title: "Première version", kind: "Commentaire sur « Taille »", trashed_at: "2026-11-28T10:00:00Z", kept: "Conservé : paiement ou présence enregistrés" },
      ],
    },
  };

  it("liste ce qui est jeté, annonce la purge et n'offre aucune suppression définitive", async () => {
    stub(CORBEILLE);
    renderPage("/projets/7/corbeille");
    expect(await screen.findByText("Plan de plantation")).toBeTruthy();
    expect(screen.getByText(/reste ici 30 jours/)).toBeTruthy();
    expect(screen.getByText(/Commentaire sur « Taille »/)).toBeTruthy();
    expect(screen.getAllByText(/^Conservé : /)).toHaveLength(1);
    expect(screen.queryByRole("button", { name: /supprimer|vider/i })).toBeNull();
  });

  it("restaure un élément avec le hub du projet, l'annonce et ramène le focus sur la liste", async () => {
    const appels = stub(CORBEILLE);
    renderPage("/projets/7/corbeille");
    fireEvent.click(await screen.findByRole("button", { name: "Restaurer Plan de plantation" }));
    await waitFor(() => expect(screen.queryByText("Plan de plantation")).toBeNull());
    const envoi = appels.find((a) => a.method === "POST" && a.url.endsWith("/recordings/11/restore"));
    expect(envoi?.hub).toBe("3");
    expect(await screen.findByText("« Plan de plantation » restauré.")).toBeTruthy();
    await attendreFocus("heading", { level: 2, name: /Éléments/ });
  });

  it("dit le refus quand le projet est en lecture seule", async () => {
    stub(CORBEILLE, { "POST /recordings/11/restore": 403 });
    renderPage("/projets/7/corbeille");
    fireEvent.click(await screen.findByRole("button", { name: "Restaurer Plan de plantation" }));
    expect((await screen.findByRole("alert")).textContent).toContain("Tu lis ce projet sans pouvoir y écrire.");
    expect(screen.getByText("Plan de plantation")).toBeTruthy();
  });

  it("dit l'état vide", async () => {
    stub({ project_trash: { ...CORBEILLE.project_trash, elements: [] } });
    renderPage("/projets/7/corbeille");
    expect(await screen.findByText("La corbeille est vide.")).toBeTruthy();
  });

  it("dit qu'un projet fermé est introuvable", async () => {
    stub({});
    renderPage("/projets/7/corbeille");
    expect(await screen.findByText(/introuvable, ou tu n'y as pas accès/)).toBeTruthy();
  });
});

describe("Éléments archivés du projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("décale un élément parti avec son parent, sans bouton propre", async () => {
    stub({
      project_archived: {
        projet: PROJET,
        tronque: false,
        elements: [
          { id: 21, title: "À faire", kind: "Colonne", archived_at: "2026-12-02T10:00:00Z", avec_parent: null },
          { id: 22, title: "Carte A", kind: "Carte", archived_at: "2026-12-02T10:00:00Z", avec_parent: "À faire" },
        ],
      },
    });
    renderPage("/projets/7/elements-archives");
    expect(await screen.findByText("À faire")).toBeTruthy();
    const enfant = screen.getByTestId("archived-child");
    expect(within(enfant).queryByRole("button")).toBeNull();
    expect(within(enfant).getByText("Revient avec son parent")).toBeTruthy();
    expect(screen.getAllByTestId("archived-item")).toHaveLength(1);
    expect(screen.getByRole("button", { name: "Restaurer À faire" })).toBeTruthy();
  });
});

describe("Projets archivés du hub", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const ARCHIVES = (extra = {}) => ({
    project_archives: {
      hub: { id: 1, name: "Semisto Wallonie" },
      dossier: null,
      admin_du_hub: true,
      corbeille_jours: 30,
      archives: [
        { id: 31, name: "Chantier rangé", dossier: "Vergers", pole_color: "#2f6b4f", peut_desarchiver: true },
        { id: 32, name: "Autre chantier", dossier: null, pole_color: "#5b5781", peut_desarchiver: false },
      ],
      corbeille: [{ id: 33, name: "Projet jeté", dossier: null, pole_color: "#5b5781", peut_desarchiver: true, trashed_at: "2026-12-01T10:00:00Z" }],
      ...extra,
    },
  });

  it("n'offre Désarchiver qu'à qui gère le projet, et montre la corbeille aux admins", async () => {
    stub(ARCHIVES());
    renderPage("/projets/archives");
    expect(await screen.findByText("Chantier rangé")).toBeTruthy();
    expect(screen.getAllByRole("button", { name: /Désarchiver/ })).toHaveLength(1);
    expect(screen.getByTestId("archives-trash-section")).toBeTruthy();
    expect(screen.getByRole("link", { name: "Restaurer depuis la corbeille du hub" })).toBeTruthy();
  });

  it("cache la corbeille aux non admins", async () => {
    stub(ARCHIVES({ admin_du_hub: false, corbeille: [] }));
    renderPage("/projets/archives");
    await screen.findByText("Chantier rangé");
    expect(screen.queryByTestId("archives-trash-section")).toBeNull();
  });

  it("désarchive avec le hub, l'annonce et garde le focus dans la page", async () => {
    const appels = stub(ARCHIVES());
    renderPage("/projets/archives?dossier=5");
    fireEvent.click(await screen.findByRole("button", { name: "Désarchiver Chantier rangé" }));
    await waitFor(() => expect(screen.queryByText("Chantier rangé")).toBeNull());
    expect(appels.some((a) => a.method === "PATCH" && a.url.endsWith("/projects/31") && a.hub === "1")).toBe(true);
    expect(appels.some((a) => a.url.includes("/my/project_archives?folder_id=5"))).toBe(true);
    expect(await screen.findByText("Projet « Chantier rangé » désarchivé.")).toBeTruthy();
    await attendreFocus("heading", { level: 1, name: "Projets archivés" });
  });

  it("dit quand un projet a été jeté, et nomme le dossier au fil d'Ariane sans renvoyer vers la v1", async () => {
    stub(ARCHIVES({ dossier: { id: 5, name: "Vergers" } }));
    renderPage("/projets/archives?dossier=5");
    await screen.findByText("Projet jeté");
    expect(screen.getByText(/jeté le/).textContent).toContain("1 décembre 2026");
    expect(screen.getByTestId("archives-dossier")).toHaveTextContent("Dossier : Vergers");
    expect(document.querySelector('a[href^="/folders"]')).toBeNull();
  });

  it("lit ?hub= : archives de ce hub, nom du hub, et pas de corbeille à ouvrir depuis un autre hub", async () => {
    const appels = stub(ARCHIVES({ hub: { id: 3, name: "Semisto Bretagne" } }));
    renderPage("/projets/archives?hub=3");
    expect(await screen.findByText("Chantier rangé")).toBeTruthy();
    expect(screen.getByText("Semisto Bretagne")).toBeTruthy();
    expect(appels.some((a) => a.url.includes("/my/project_archives") && a.hub === "3")).toBe(true);
    expect(screen.queryByRole("link", { name: "Restaurer depuis la corbeille du hub" })).toBeNull();
    expect(screen.getByText(/passe sur le hub « Semisto Bretagne »/)).toBeTruthy();
  });

  it("dit un refus project_admins_only sans inviter à réessayer", async () => {
    stub(ARCHIVES(), { "PATCH /projects/31": 403 }, "project_admins_only");
    renderPage("/projets/archives");
    fireEvent.click(await screen.findByRole("button", { name: "Désarchiver Chantier rangé" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte.textContent).toContain("Seuls les admins");
    expect(alerte.textContent).not.toContain("Réessaie");
  });
});
