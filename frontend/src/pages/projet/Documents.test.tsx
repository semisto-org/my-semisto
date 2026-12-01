import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { Coffre, Dossier, FicheProjet } from "../../api/documents";
import type { MesProjets } from "../../api/myProjects";
import { cheminVers, taille } from "./Documents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }, { id: 2, name: "Semisto Catalunya", role: "member", default: false }],
    grants: [],
  },
};

const jours = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString();

const PROJETS: MesProjets = {
  vue: "tous",
  hubs: [{ id: 1, name: "Semisto Wallonie" }, { id: 2, name: "Semisto Catalunya" }],
  projets: [
    {
      id: 7, name: "Forêt comestible d'Erpent", hub_id: 2, kind: "Standard", pole: null, resume: null, archived: false, hq: false,
      member: true, starred: false, read_only: false, membres: [], membres_total: 0, derniere_activite: jours(1), nouveau: false,
    },
  ],
};

const FICHE: FicheProjet = {
  id: 7, name: "Forêt comestible d'Erpent", status: "active", writable: true,
  tools: [
    { id: 1, kind: "message_board", name: "Messages", enabled: true, root_recording_id: 50 },
    { id: 2, kind: "todoset", name: "Tâches", enabled: true, root_recording_id: 60 },
    { id: 3, kind: "vault", name: "Docs & fichiers", enabled: true, root_recording_id: 100 },
  ],
};

const base = (id: number, title: string, parent: number | null, age: number) => ({
  id, title, bucket_id: 7, parent_id: parent, created_at: jours(age), updated_at: jours(age),
});

const dossier = (id: number, title: string, parent: number | null, age: number, folders: Dossier[] = [], items: Dossier["items"] = []): Dossier => ({
  ...base(id, title, parent, age), recordable_type: "Vault", folders, items,
});

const COFFRE: Coffre = {
  truncated: false,
  vault: dossier(100, "Docs & fichiers", null, 30,
    [
      dossier(101, "Plans", 100, 20, [dossier(102, "Archives", 101, 15)], [{ ...base(301, "Plan de plantation", 101, 3), recordable_type: "Document" }]),
      dossier(103, "Administratif", 100, 1),
    ],
    [
      { ...base(201, "Compte rendu de visite", 100, 2), recordable_type: "Document" },
      { ...base(202, "Bilan 2026.pdf", 100, 10), recordable_type: "Upload", file: { filename: "Bilan 2026.pdf", content_type: "application/pdf", byte_size: 2_516_582 } },
      { ...base(203, "Tableau des semis", 100, 5), recordable_type: "CloudLink", cloud_link: { url: "https://docs.example.org/tableau", service: null } },
      { ...base(204, "Lien douteux", 100, 6), recordable_type: "CloudLink", cloud_link: { url: "javascript:alert(1)", service: null } },
    ],
  ),
};

type Options = { fiche?: Partial<FicheProjet>; coffre?: Coffre; coffreEnPanne?: { fois: number }; seul?: Record<number, Dossier> };

function stub(o: Options = {}) {
  const appels: { url: string; hub: string | null }[] = [];
  const fiche = { ...structuredClone(FICHE), ...o.fiche };
  const coffre = structuredClone(o.coffre ?? COFFRE);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init: RequestInit = {}) => {
      const headers = (init.headers ?? {}) as Record<string, string>;
      appels.push({ url, hub: headers["X-Hub-Id"] ?? null });
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      if (url.endsWith("/me")) return ok(ME);
      if (url.includes("/my/projects")) return ok({ my_projects: structuredClone(PROJETS) });
      if (/\/projects\/7$/.test(url)) return ok({ project: fiche });
      if (/\/projects\/\d+$/.test(url)) return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
      if (url.includes("/vaults/100?recursive=true")) {
        if (o.coffreEnPanne && o.coffreEnPanne.fois > 0) {
          o.coffreEnPanne.fois -= 1;
          return Promise.resolve(new Response("{}", { status: 500 }));
        }
        return ok(coffre);
      }
      const seul = /\/vaults\/(\d+)$/.exec(url);
      if (seul && o.seul?.[Number(seul[1])]) return ok({ vault: o.seul[Number(seul[1])], truncated: false });
      return Promise.resolve(new Response(JSON.stringify({ error: { code: "not_found" } }), { status: 404 }));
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

const titres = () => [...document.querySelectorAll("li[data-type] p a")].map((a) => a.textContent);

describe("Documents d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la racine : en-tête du projet, onglets v1, éléments typés, tout part avec le hub du projet", async () => {
    const appels = stub();
    renderPage("/projets/7/documents");
    expect(await screen.findByRole("heading", { level: 2, name: "Docs & fichiers" })).toBeInTheDocument();
    const h1 = screen.getByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(within(h1.closest("header") as HTMLElement).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projets");
    const onglets = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(onglets).getByRole("link", { name: "Messages" })).toHaveAttribute("href", "/ouvrir/recording/50");
    expect(within(onglets).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/ouvrir/recording/60");
    expect(within(onglets).getByText("Documents")).toHaveAttribute("aria-current", "page");

    // Tous les appels de contenu portent le hub du projet, pas celui de la session.
    expect(appels.filter((a) => a.url.includes("/projects/7") || a.url.includes("/vaults/")).every((a) => a.hub === "2")).toBe(true);

    // Un dossier s'ouvre dans React, le reste dans la v1.
    expect(screen.getByRole("link", { name: "Plans" })).toHaveAttribute("href", "/projets/7/documents/101");
    expect(screen.getByRole("link", { name: "Compte rendu de visite" })).toHaveAttribute("href", "/ouvrir/recording/201");
    expect(screen.getByRole("link", { name: "Bilan 2026.pdf" })).toHaveAttribute("href", "/ouvrir/recording/202");
    expect(screen.getByRole("link", { name: "Tableau des semis" })).toHaveAttribute("href", "/ouvrir/recording/203");

    // Le type se lit sur chaque ligne.
    expect(screen.getByText(/^Dossier · 2 éléments/)).toBeInTheDocument();
    expect(screen.getByText(/^Dossier · vide/)).toBeInTheDocument();
    expect(screen.getByText(/^Fichier PDF · 2,4 Mo/)).toBeInTheDocument();
    expect(screen.getByText(/^Lien cloud · docs\.example\.org/)).toBeInTheDocument();
    expect(screen.getAllByText(/^Document/).length).toBeGreaterThan(0);

    // Le lien cloud s'ouvre aussi lui-même, en nouvel onglet annoncé ; une URL non web, jamais.
    const externe = screen.getByRole("link", { name: "Ouvrir le lien Tableau des semis (nouvel onglet)" });
    expect(externe).toHaveAttribute("href", "https://docs.example.org/tableau");
    expect(externe).toHaveAttribute("target", "_blank");
    expect(externe).toHaveAttribute("rel", "noopener noreferrer");
    expect(screen.queryByRole("link", { name: /Ouvrir le lien Lien douteux/ })).not.toBeInTheDocument();

    // Projet modifiable : les trois gestes, vers la v1, dans ce dossier.
    expect(screen.getByRole("link", { name: "Nouveau document" })).toHaveAttribute("href", "/ouvrir/recording/100?geste=nouveau_document");
    expect(screen.getByRole("link", { name: "Ajouter un fichier" })).toHaveAttribute("href", "/ouvrir/recording/100");
    expect(screen.getByRole("link", { name: "Nouveau dossier" })).toHaveAttribute("href", "/ouvrir/recording/100");
    expect(screen.getByRole("link", { name: "Ouvrir dans l'ancienne version" })).toHaveAttribute("href", "/ouvrir/recording/100");
    // À la racine, pas de fil d'Ariane.
    expect(screen.queryByRole("navigation", { name: "Dossiers" })).not.toBeInTheDocument();
  });

  it("un sous-dossier : fil d'Ariane jusqu'à lui, état vide, gestes dans ce dossier", async () => {
    stub();
    renderPage("/projets/7/documents/102");
    expect(await screen.findByRole("heading", { level: 2, name: "Archives" })).toBeInTheDocument();
    const fil = screen.getByRole("navigation", { name: "Dossiers" });
    expect(within(fil).getByRole("link", { name: "Docs & fichiers" })).toHaveAttribute("href", "/projets/7/documents");
    expect(within(fil).getByRole("link", { name: "Plans" })).toHaveAttribute("href", "/projets/7/documents/101");
    expect(within(fil).getByText("Archives")).toHaveAttribute("aria-current", "page");
    expect(screen.getByText("Ce dossier est vide.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Nouveau document" })).toHaveAttribute("href", "/ouvrir/recording/102?geste=nouveau_document");
  });

  it("ouvrir un dossier depuis la liste reste dans React et y porte le focus", async () => {
    stub();
    const router = renderPage("/projets/7/documents");
    await screen.findByRole("heading", { level: 2, name: "Docs & fichiers" });
    await router.navigate("/projets/7/documents/101");
    const titre = await screen.findByRole("heading", { level: 2, name: "Plans" });
    await waitFor(() => expect(document.activeElement).toBe(titre));
    expect(screen.getByRole("link", { name: "Plan de plantation" })).toHaveAttribute("href", "/ouvrir/recording/301");
  });

  it("trie par nom ou par date, dossiers d'abord, et filtre sur le nom", async () => {
    stub();
    renderPage("/projets/7/documents");
    await screen.findByRole("heading", { level: 2, name: "Docs & fichiers" });
    expect(titres()).toEqual(["Administratif", "Plans", "Compte rendu de visite", "Bilan 2026.pdf", "Lien douteux", "Tableau des semis"]);
    expect(screen.getByRole("button", { name: "Par nom" })).toHaveAttribute("aria-pressed", "true");

    fireEvent.click(screen.getByRole("button", { name: "Récents" }));
    expect(titres()).toEqual(["Administratif", "Plans", "Compte rendu de visite", "Bilan 2026.pdf", "Tableau des semis", "Lien douteux"]);

    fireEvent.change(screen.getByRole("searchbox", { name: "Filtrer par nom" }), { target: { value: "plan" } });
    expect(titres()).toEqual(["Plans"]);
    expect(screen.getByRole("status")).toHaveTextContent("1 élément.");

    fireEvent.change(screen.getByRole("searchbox", { name: "Filtrer par nom" }), { target: { value: "verger" } });
    expect(screen.getByText(/Aucun élément ne correspond à/, { selector: "p:not([role])" })).toBeInTheDocument();
    expect(screen.getByRole("status")).toHaveTextContent("Aucun élément ne correspond à « verger ».");
  });

  it("projet en lecture seule : aucun geste d'écriture", async () => {
    stub({ fiche: { writable: false } });
    renderPage("/projets/7/documents");
    await screen.findByRole("heading", { level: 2, name: "Docs & fichiers" });
    expect(screen.getByText("Lecture seule")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Nouveau document/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Ajouter un fichier" })).not.toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Nouveau dossier" })).not.toBeInTheDocument();
  });

  it("projet archivé : lecture seule aussi", async () => {
    stub({ fiche: { status: "archived" } });
    renderPage("/projets/7/documents");
    await screen.findByRole("heading", { level: 2, name: "Docs & fichiers" });
    expect(screen.queryByRole("link", { name: /Nouveau document/ })).not.toBeInTheDocument();
  });

  it("erreur de chargement : Réessayer recharge et rend le focus au titre", async () => {
    stub({ coffreEnPanne: { fois: 3 } });
    renderPage("/projets/7/documents");
    fireEvent.click(await screen.findByRole("button", { name: "Réessayer" }, { timeout: 6000 }));
    expect(await screen.findByRole("heading", { level: 2, name: "Docs & fichiers" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 1 })));
  }, 10_000);

  it("projet introuvable ou d'un hub qui n'est pas le mien", async () => {
    stub();
    renderPage("/projets/99/documents");
    expect(await screen.findByText("Ce projet est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  it("dossier introuvable dans l'arbre complet", async () => {
    stub();
    renderPage("/projets/7/documents/999");
    expect(await screen.findByText("Ce dossier est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Revenir aux documents" })).toHaveAttribute("href", "/projets/7/documents");
  });

  it("arbre tronqué : le dossier se lit seul, mais seulement s'il est de ce projet", async () => {
    const tronque: Coffre = { truncated: true, vault: { ...dossier(100, "Docs & fichiers", null, 30), folders: [], items: [] } };
    stub({ coffre: tronque, seul: { 500: dossier(500, "Très profond", 499, 1), 600: { ...dossier(600, "Ailleurs", 1, 1), bucket_id: 8 } } });
    renderPage("/projets/7/documents/500");
    expect(await screen.findByRole("heading", { level: 2, name: "Très profond" })).toBeInTheDocument();
    expect(within(screen.getByRole("navigation", { name: "Dossiers" })).getByText("…")).toBeInTheDocument();
    cleanup();
    renderPage("/projets/7/documents/600");
    expect(await screen.findByText("Ce dossier est introuvable, ou tu n'y as pas accès.")).toBeInTheDocument();
  });

  it("pas d'outil Documents : on le dit, et la v1 reste à portée", async () => {
    stub({ fiche: { tools: FICHE.tools.filter((t) => t.kind !== "vault") } });
    renderPage("/projets/7/documents");
    expect(await screen.findByText(/Ce projet n'a pas d'outil Documents\./)).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ouvrir le projet dans l'ancienne version" })).toHaveAttribute("href", "/ouvrir/projet/7");
  });
});

describe("outils du coffre", () => {
  it("taille lisible en français", () => {
    expect(taille(1)).toBe("1 octet");
    expect(taille(900)).toBe("900 octets");
    expect(taille(1536)).toBe("1,5 Ko");
    expect(taille(3 * 1024 ** 3)).toBe("3 Go");
  });

  it("chemin vers un dossier", () => {
    expect(cheminVers(COFFRE.vault, 102)?.map((d) => d.id)).toEqual([100, 101, 102]);
    expect(cheminVers(COFFRE.vault, 404)).toBeNull();
  });
});
