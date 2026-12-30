import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, renderHook, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { useProjectMessages, type TableMessage, type ProjectMessages } from "../../api/projectMessages";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const message = (id: number, title: string, extra: Partial<TableMessage> = {}): TableMessage => ({
  id, title, category: null, auteur: { id: 2, name: "Julie Exemple" }, created_at: "2026-11-20T10:00:00Z",
  extrait: null, commentaires: 0, epingle: false, lu: true, ...extra,
});

const ANNOUNCEMENT = { id: 10, label: "📢 Annonce" };
const QUESTION = { id: 11, label: "👋 Question" };

const DATA: ProjectMessages = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, archived: false, writable: true },
  outils: { taches: 70, documents: 71 },
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
  categories: [ANNOUNCEMENT, QUESTION],
  messages: [
    message(101, "Règles du chantier", { epingle: true }),
    message(102, "Plantation samedi", { category: ANNOUNCEMENT, extrait: "On commence à 9 h au verger.", commentaires: 3, lu: false }),
    message(103, "Qui a la clé ?", { category: QUESTION, commentaires: 1 }),
  ],
};

function stub(answer: ProjectMessages | number = DATA) {
  const calls: string[] = [];
  let failures = typeof answer === "number" ? 3 : 0; // 3 : la première tentative et les deux reprises de la requête
  const data = typeof answer === "number" ? structuredClone(DATA) : structuredClone(answer);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (failures > 0 && typeof answer === "number" && url.includes("/messages")) {
        failures -= answer < 500 ? 0 : 1;
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: answer }));
      }
      return Promise.resolve(new Response(JSON.stringify({ project_messages: data }), { status: 200 }));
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

describe("Messages d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  const status = () => document.querySelector('p.sr-only[role="status"]');

  it("en-tête, onglets entre écrans v2, épinglés en tête, lignes étirées vers la page v2 du message", async () => {
    const calls = stub();
    renderPage("/projects/7/messages");
    const title = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(calls.some((u) => u.endsWith("/api/v1/my/projects/7/messages"))).toBe(true);
    expect(within(title.closest("header")!).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projects");

    const nav = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(nav).getByRole("link", { name: "Messages" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Accueil du projet" })).toHaveAttribute("href", "/projects/7");
    expect(within(nav).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/projects/7/tasks");
    expect(within(nav).getByRole("link", { name: "Documents" })).toHaveAttribute("href", "/projects/7/documents");
    expect(within(nav).queryByRole("link", { name: "Activité" })).toBeNull();
    expect(within(nav).getAllByRole("link").map((l) => l.textContent).slice(0, 2)).toEqual(["Accueil du projet", "Messages"]);
    expect(screen.queryByRole("link", { name: /ancienne version/ })).toBeNull();
    expect(screen.getByRole("link", { name: /Nouveau message/ })).toHaveAttribute("href", "/projects/7/messages/new");

    const pinned = screen.getByRole("region", { name: "Épinglés" });
    expect(within(pinned).getByRole("link", { name: "Règles du chantier" })).toHaveAttribute("href", "/projects/7/messages/101");

    const link = screen.getByRole("link", { name: /^Plantation samedi\s*\(non lu\)$/ });
    const plantation = link.closest("li")!;
    expect(within(plantation).getByText("📢 Annonce")).toBeInTheDocument();
    expect(within(plantation).getByText("On commence à 9 h au verger.")).toBeInTheDocument();
    expect(within(plantation).getByText("3 commentaires")).toBeInTheDocument();
    expect(within(plantation).getByText(/Julie Exemple/)).toBeInTheDocument();
    expect(within(plantation).getByText("20 nov. 2026")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Qui a la clé ?" }).closest("li")).toHaveTextContent("1 commentaire");
    expect(status()?.textContent).toBe("");
  });

  it("le filtre par catégorie réduit la liste et l'annonce, « Tous les messages » aussi", async () => {
    stub();
    renderPage("/projects/7/messages");
    const filter = await screen.findByRole("button", { name: "👋 Question" });
    fireEvent.click(filter);
    expect(filter).toHaveAttribute("aria-pressed", "true");
    expect(screen.queryByRole("link", { name: /Plantation samedi/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Épinglés" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Qui a la clé ?" })).toBeInTheDocument();
    expect(status()?.textContent).toBe("1 message dans 👋 Question.");

    fireEvent.click(screen.getByRole("button", { name: "Tous les messages" }));
    expect(screen.getByRole("link", { name: /Plantation samedi/ })).toBeInTheDocument();
    expect(status()?.textContent).toBe("Tous les messages : 3 messages.");
  });

  it("une catégorie vide, entrée par l'URL : état vide, puis retour à tous avec le focus sur « Tous les messages »", async () => {
    stub({ ...DATA, messages: [message(103, "Qui a la clé ?", { category: QUESTION })] });
    renderPage("/projects/7/messages?category=10");
    expect(await screen.findByText("Aucun message dans cette catégorie.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "📢 Annonce" })).toHaveAttribute("aria-pressed", "true");
    expect(status()?.textContent).toBe("");
    fireEvent.click(screen.getByRole("button", { name: "Voir tous les messages" }));
    expect(screen.getByRole("link", { name: "Qui a la clé ?" })).toBeInTheDocument();
    const all = screen.getByRole("button", { name: "Tous les messages" });
    expect(all).toHaveAttribute("aria-pressed", "true");
    await waitFor(() => expect(all).toHaveFocus());
    expect(status()?.textContent).toBe("Tous les messages : 1 message.");
  });

  it("Continuer la rédaction : mes brouillons du tableau, repris dans le composeur v2", async () => {
    stub({
      ...DATA,
      brouillons: [
        { id: 5, title: "Compte rendu", publish_at: "2026-12-03T08:00:00Z", extrait: "Première version" },
        { id: 6, title: null, publish_at: null, extrait: null },
      ],
    });
    renderPage("/projects/7/messages");
    const block = await screen.findByRole("region", { name: "Continuer la rédaction…" });
    expect(within(block).getByRole("link", { name: "Compte rendu" })).toHaveAttribute("href", "/projects/7/messages/new?board=72&draft=5");
    expect(within(block).getByText(/Publication le 3 déc/)).toBeInTheDocument();
    expect(within(block).getByText("Première version")).toBeInTheDocument();
    expect(within(block).getByRole("link", { name: "Brouillon sans titre" })).toHaveAttribute("href", "/projects/7/messages/new?board=72&draft=6");
    expect(within(block).getByRole("link", { name: "Compte rendu" })).toHaveAccessibleDescription("Première version");
  });

  it("plusieurs tableaux : un onglet par tableau, `?board=` choisit celui affiché", async () => {
    const calls = stub({
      ...DATA,
      tableaux: [{ id: 72, title: "Tableau de messages" }, { id: 73, title: "Annonces" }],
      tableau: { id: 73, title: "Annonces" },
    });
    renderPage("/projects/7/messages?board=73");
    const nav = await screen.findByRole("navigation", { name: "Outils du projet" });
    expect(calls.some((u) => u.endsWith("/my/projects/7/messages?board=73"))).toBe(true);
    expect(within(nav).getByRole("link", { name: "Tableau de messages" })).toHaveAttribute("href", "/projects/7/messages");
    expect(within(nav).getByRole("link", { name: "Tableau de messages" })).not.toHaveAttribute("aria-current");
    expect(within(nav).getByRole("link", { name: "Annonces" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Annonces" })).toHaveAttribute("href", "/projects/7/messages?board=73");
    expect(screen.getByRole("link", { name: /Nouveau message/ })).toHaveAttribute("href", "/projects/7/messages/new?board=73");
  });

  it("lecture seule : pas de « Nouveau message »", async () => {
    stub({ ...DATA, projet: { ...DATA.projet, writable: false } });
    renderPage("/projects/7/messages");
    await screen.findByRole("link", { name: /Plantation samedi/ });
    expect(screen.queryByRole("link", { name: /Nouveau message/ })).not.toBeInTheDocument();
  });

  it("tableau vide, sans outils Tâches ni Documents", async () => {
    stub({ ...DATA, outils: { taches: null, documents: null }, categories: [], messages: [] });
    renderPage("/projects/7/messages");
    expect(await screen.findByText("Aucun message pour l'instant.")).toBeInTheDocument();
    expect(screen.queryAllByRole("link", { name: "Tâches" }).filter((l) => l.getAttribute("href") !== "/tasks")).toEqual([]);
    expect(screen.queryByRole("group", { name: "Catégories" })).not.toBeInTheDocument();
  });

  it("projet sans tableau de messages", async () => {
    stub({ ...DATA, tableaux: [], tableau: null, categories: [], messages: [] });
    renderPage("/projects/7/messages");
    expect(await screen.findByText("Ce projet n'a pas de tableau de messages.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Nouveau message/ })).not.toBeInTheDocument();
  });

  it("erreur : « Réessayer » recharge et rend le focus au titre", async () => {
    stub(500);
    renderPage("/projects/7/messages");
    const retry = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    fireEvent.click(retry);
    const title = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    await waitFor(() => expect(title).toHaveFocus());
    expect(screen.getByRole("link", { name: /Plantation samedi/ })).toBeInTheDocument();
  });

  for (const code of [404, 403]) {
    it(`projet introuvable ou fermé (${code}) : le dit, sans réessayer`, async () => {
      stub(code);
      renderPage("/projects/7/messages");
      expect(await screen.findByText(/Ce projet est introuvable, ou tu n'y as pas accès./)).toBeInTheDocument();
      expect(screen.queryByRole("button", { name: "Réessayer" })).not.toBeInTheDocument();
    });
  }

  it("identifiant invalide : introuvable, sans appel", async () => {
    const calls = stub();
    renderPage("/projects/abc/messages");
    expect(await screen.findByText(/Ce projet est introuvable/)).toBeInTheDocument();
    expect(calls.some((u) => u.includes("/messages"))).toBe(false);
  });

  // Changer de tableau est une navigation, que ce banc n'emprunte pas (Node 24
  // et jsdom). On prouve le mécanisme dont l'écran dépend : pendant le
  // chargement du tableau suivant, les données du précédent restent là, si
  // bien que l'en-tête et les onglets restent montés et l'onglet activé garde
  // le focus ; l'annonce, elle, se tait tant que `isPlaceholderData`.
  it("changer de tableau garde les données affichées le temps de charger le suivant", async () => {
    let released: () => void = () => {};
    const waiting = new Promise<void>((r) => (released = r));
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation(async (url: string) => {
        const second = url.includes("board=73");
        if (second) await waiting;
        const body = second ? { ...DATA, tableau: { id: 73, title: "Annonces" }, messages: [] } : DATA;
        return new Response(JSON.stringify({ project_messages: body }), { status: 200 });
      }),
    );
    const client = makeQueryClient();
    const { result, rerender } = renderHook(({ tableau: table }: { tableau: string | null }) => useProjectMessages(7, table), {
      initialProps: { tableau: null as string | null },
      wrapper: ({ children }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>,
    });
    await waitFor(() => expect(result.current.data?.tableau?.id).toBe(72));

    rerender({ tableau: "73" });
    expect(result.current.data?.tableau?.id).toBe(72);
    expect(result.current.isPlaceholderData).toBe(true);

    released();
    await waitFor(() => expect(result.current.data?.tableau?.id).toBe(73));
    expect(result.current.isPlaceholderData).toBe(false);
  });
});
