import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../app/App";
import type { MesProjets, Projet } from "../api/myProjects";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const il_y_a_deux_jours = new Date(Date.now() - 2 * 86_400_000).toISOString();

const projet = (id: number, name: string, extra: Partial<Projet> = {}): Projet => ({
  id, name, hub_id: 1, kind: "Standard", pole: null, resume: null, archived: false, hq: false,
  member: true, starred: false, read_only: false,
  membres: [{ id: 2, name: "Julie" }, { id: 3, name: "Tom" }, { id: 4, name: "Zoé" }], membres_total: 5,
  derniere_activite: il_y_a_deux_jours, nouveau: false, ...extra,
});

const MIENS: MesProjets = {
  vue: "miens",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  projets: [
    projet(1, "Verger des Sources", { starred: true, pole: { key: "academy", label: "Academy", color: "#b01a19" } }),
    projet(2, "Forêt comestible d'Erpent", { nouveau: true, resume: "Plantation participative au printemps." }),
    projet(3, "Coordination Europe", { hub_id: 2 }),
    projet(4, "Ancien chantier", { archived: true }),
  ],
};

const TOUS: MesProjets = {
  ...MIENS,
  vue: "tous",
  projets: [...MIENS.projets, projet(5, "Pépinière-école", { member: false, read_only: true })],
};

function stub(reponses: { miens?: MesProjets | null; tous?: MesProjets } = {}) {
  const appels: { url: string; method: string; hub: string | null }[] = [];
  // Des copies : épingler change l'état du « serveur », jamais celui des autres tests.
  const miens = reponses.miens === undefined ? structuredClone(MIENS) : reponses.miens;
  const tous = structuredClone(reponses.tous ?? TOUS);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, method: init.method ?? "GET", hub: headers["X-Hub-Id"] ?? null });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (url.includes("/star")) {
        const id = Number(url.match(/projects\/(\d+)\/star/)?.[1]);
        for (const liste of [miens?.projets ?? [], tous.projets]) for (const p of liste) if (p.id === id) p.starred = init.method === "PATCH";
        return Promise.resolve(new Response(JSON.stringify({}), { status: 200 }));
      }
      const donnees = url.includes("vue=tous") ? tous : miens;
      if (!donnees) return Promise.resolve(new Response("{}", { status: 500 }));
      return Promise.resolve(new Response(JSON.stringify({ my_projects: donnees }), { status: 200 }));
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
}

describe("Projets", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("mes projets par défaut : épinglés en tête, les autres dessous, l'archivé replié", async () => {
    const appels = stub();
    renderPage("/projets");
    const epingles = await screen.findByRole("region", { name: "Épinglés" });
    expect(appels.some((a) => a.url.endsWith("/my/projects?vue=miens"))).toBe(true);
    expect(within(epingles).getByRole("link", { name: "Verger des Sources" })).toHaveAttribute("href", "/projets/1");
    expect(within(epingles).getByText("Academy")).toBeInTheDocument();
    const autres = screen.getByRole("region", { name: "Les autres" });
    expect(within(autres).getByRole("link", { name: "Forêt comestible d'Erpent" })).toBeInTheDocument();
    expect(within(autres).queryByText("Verger des Sources")).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Mes projets" })).toHaveAttribute("aria-pressed", "true");
    expect(screen.getByText("Projets archivés").closest("details")).not.toHaveAttribute("open");
    expect(screen.getByRole("link", { name: /Gérer les projets archivés/ }).getAttribute("href")).toBe("/projets/archives?hub=1");
    expect(screen.getByRole("link", { name: "Nouveau projet" })).toHaveAttribute("href", "/projets/nouveau");
  });

  it("le point nouveau se dit aussi aux lecteurs d'écran, et les membres sont nommés", async () => {
    stub();
    renderPage("/projets");
    await screen.findByRole("region", { name: "Les autres" });
    expect(screen.getByText("(du nouveau depuis ta dernière visite)")).toBeInTheDocument();
    expect(screen.getAllByRole("img", { name: "Membres : Julie, Tom, Zoé et 2 autres" }).length).toBeGreaterThan(0);
    expect(screen.getAllByText("A bougé il y a 2 jours").length).toBeGreaterThan(0);
  });

  it("épingler part avec le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets");
    fireEvent.click(await screen.findByRole("button", { name: "Épingler Coordination Europe" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/3/star") && a.method === "PATCH" && a.hub === "2")).toBe(true));
    await waitFor(() => expect(screen.getByRole("status")).toHaveTextContent("Coordination Europe épinglé."));
    // La carte a rejoint les épinglés, et le focus l'a suivie.
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getByRole("region", { name: "Épinglés" })).getByRole("button", { name: "Désépingler Coordination Europe" })));
    fireEvent.click(screen.getByRole("button", { name: "Désépingler Verger des Sources" }));
    await waitFor(() => expect(appels.some((a) => a.url.endsWith("/projects/1/star") && a.method === "DELETE" && a.hub === "1")).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("button", { name: "Épingler Verger des Sources" })));
    // Une annonce d'épingle ne masque pas ce que dit ensuite un filtre.
    fireEvent.click(within(screen.getByRole("group", { name: "Hubs affichés" })).getByRole("button", { name: "Semisto Catalunya" }));
    expect(screen.getByRole("status")).toHaveTextContent(/^Vue filtrée\./);
  });

  it("tous les projets : la vue part dans la requête, lecture seule marquée, pas d'épingle hors de mes projets", async () => {
    const appels = stub();
    renderPage("/projets?vue=tous");
    const carte = (await screen.findByRole("link", { name: "Pépinière-école" })).closest("li")!;
    expect(appels.some((a) => a.url.endsWith("/my/projects?vue=tous"))).toBe(true);
    expect(within(carte).getByText("Lecture seule")).toBeInTheDocument();
    const mien = screen.getByRole("link", { name: "Forêt comestible d'Erpent" }).closest("li")!;
    expect(within(mien).getByText("Membre")).toBeInTheDocument();
    expect(within(carte).queryByRole("button", { name: /pingler/ })).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Tous les projets" })).toHaveAttribute("aria-pressed", "true");
  });

  it("la recherche ignore les accents, le filtre de hub dit que la vue est filtrée", async () => {
    stub();
    renderPage("/projets");
    await screen.findByRole("region", { name: "Les autres" });
    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher un projet" }), { target: { value: "foret" } });
    expect(screen.getByText("Forêt comestible d'Erpent")).toBeInTheDocument();
    expect(screen.queryByText("Verger des Sources")).not.toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("1 projet.");
    fireEvent.change(screen.getByRole("searchbox", { name: "Chercher un projet" }), { target: { value: "" } });
    expect(screen.getByText("Semisto Catalunya", { selector: "li span" })).toBeInTheDocument();
    fireEvent.click(within(screen.getByRole("group", { name: "Hubs affichés" })).getByRole("button", { name: "Semisto Catalunya" }));
    expect(screen.queryByText("Coordination Europe")).not.toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Vue filtrée. 3 projets.");
    fireEvent.click(screen.getByRole("button", { name: "Tout afficher" }));
    expect(screen.getByText("Coordination Europe")).toBeInTheDocument();
  });

  it("aucun projet à moi : on propose de voir tous les projets", async () => {
    stub({ miens: { ...MIENS, hubs: [{ id: 1, name: "Semisto Wallonie" }], projets: [] } });
    renderPage("/projets");
    expect(await screen.findByText("Tu ne fais encore partie d'aucun projet.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Voir tous les projets" })).toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Hubs affichés" })).not.toBeInTheDocument();
  });

  it("dit quand la liste ne charge pas", async () => {
    stub({ miens: null });
    renderPage("/projets");
    expect(await screen.findByText("Impossible de charger les projets.", {}, { timeout: 5000 })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Réessayer" })).toBeInTheDocument();
  });
});
