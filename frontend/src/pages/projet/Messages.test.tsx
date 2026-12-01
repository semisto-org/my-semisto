import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MessageDuTableau, MessagesDuProjet } from "../../api/projectMessages";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const message = (id: number, title: string, extra: Partial<MessageDuTableau> = {}): MessageDuTableau => ({
  id, title, category: null, auteur: { id: 2, name: "Julie Exemple" }, created_at: "2026-11-20T10:00:00Z",
  extrait: null, commentaires: 0, epingle: false, lu: true, ...extra,
});

const ANNONCE = { id: 10, label: "📢 Annonce" };
const QUESTION = { id: 11, label: "👋 Question" };

const DONNEES: MessagesDuProjet = {
  projet: { id: 7, name: "Forêt comestible d'Erpent", hub_id: 1, archived: false, writable: true },
  outils: { taches: 70, documents: 71 },
  tableau: { id: 72, title: "Tableau de messages" },
  categories: [ANNONCE, QUESTION],
  messages: [
    message(101, "Règles du chantier", { epingle: true }),
    message(102, "Plantation samedi", { category: ANNONCE, extrait: "On commence à 9 h au verger.", commentaires: 3, lu: false }),
    message(103, "Qui a la clé ?", { category: QUESTION, commentaires: 1 }),
  ],
};

function stub(reponse: MessagesDuProjet | number = DONNEES) {
  const appels: string[] = [];
  let echecs = typeof reponse === "number" ? 3 : 0; // 3 : la première tentative et les deux reprises de la requête
  const donnees = typeof reponse === "number" ? structuredClone(DONNEES) : structuredClone(reponse);
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      if (echecs > 0 && typeof reponse === "number") {
        echecs -= reponse === 404 ? 0 : 1;
        return Promise.resolve(new Response(JSON.stringify({ error: { code: "x" } }), { status: reponse }));
      }
      return Promise.resolve(new Response(JSON.stringify({ project_messages: donnees }), { status: 200 }));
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

describe("Messages d'un projet", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("en-tête, onglets vers la v1, épinglés en tête, lignes étirées vers la v1", async () => {
    const appels = stub();
    renderPage("/projets/7/messages");
    const titre = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(appels.some((u) => u.endsWith("/api/v1/my/projects/7/messages"))).toBe(true);
    expect(within(titre.closest("header")!).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projets");

    const nav = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(nav).getByText("Messages")).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/ouvrir/recording/70");
    expect(within(nav).getByRole("link", { name: "Documents" })).toHaveAttribute("href", "/ouvrir/recording/71");
    expect(within(nav).getByRole("link", { name: "Ouvrir dans l'ancienne version" })).toHaveAttribute("href", "/ouvrir/recording/72");
    expect(screen.getByRole("link", { name: /Nouveau message/ })).toHaveAttribute("href", "/ouvrir/nouveau_message/72");

    const epingles = screen.getByRole("region", { name: "Épinglés" });
    expect(within(epingles).getByRole("link", { name: "Règles du chantier" })).toHaveAttribute("href", "/ouvrir/recording/101");

    const plantation = screen.getByRole("link", { name: "Plantation samedi" }).closest("li")!;
    expect(within(plantation).getByText("📢 Annonce")).toBeInTheDocument();
    expect(within(plantation).getByText("On commence à 9 h au verger.")).toBeInTheDocument();
    expect(within(plantation).getByText("3 commentaires")).toBeInTheDocument();
    expect(within(plantation).getByText("(non lu)")).toBeInTheDocument();
    expect(within(plantation).getByText(/Julie Exemple/)).toBeInTheDocument();
    expect(within(plantation).getByText("20 nov. 2026")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Qui a la clé ?" }).closest("li")).toHaveTextContent("1 commentaire");
  });

  it("le filtre par catégorie réduit la liste, l'URL le garde, et une catégorie vide le dit", async () => {
    stub();
    const router = renderPage("/projets/7/messages");
    const filtre = await screen.findByRole("button", { name: "👋 Question" });
    fireEvent.click(filtre);
    expect(filtre).toHaveAttribute("aria-pressed", "true");
    expect(screen.queryByRole("link", { name: "Plantation samedi" })).not.toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Épinglés" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Qui a la clé ?" })).toBeInTheDocument();
    expect(router.state.location.search).toBe("?categorie=11");
    expect(screen.getByText("1 message dans 👋 Question.")).toBeInTheDocument();

    fireEvent.click(screen.getByRole("button", { name: "Tous les messages" }));
    expect(screen.getByRole("link", { name: "Plantation samedi" })).toBeInTheDocument();
  });

  it("une catégorie sans message : état vide et retour à tous", async () => {
    stub({ ...DONNEES, messages: [message(103, "Qui a la clé ?", { category: QUESTION })] });
    renderPage("/projets/7/messages?categorie=10");
    expect(await screen.findByText("Aucun message dans cette catégorie.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Voir tous les messages" }));
    expect(screen.getByRole("link", { name: "Qui a la clé ?" })).toBeInTheDocument();
  });

  it("lecture seule : ni « Nouveau message »", async () => {
    stub({ ...DONNEES, projet: { ...DONNEES.projet, writable: false } });
    renderPage("/projets/7/messages");
    await screen.findByRole("link", { name: "Plantation samedi" });
    expect(screen.queryByRole("link", { name: /Nouveau message/ })).not.toBeInTheDocument();
  });

  it("tableau vide, sans outils Tâches ni Documents", async () => {
    stub({ ...DONNEES, outils: { taches: null, documents: null }, categories: [], messages: [] });
    renderPage("/projets/7/messages");
    expect(await screen.findByText("Aucun message pour l'instant.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: "Tâches" })).not.toBeInTheDocument();
    expect(screen.queryByRole("group", { name: "Catégories" })).not.toBeInTheDocument();
  });

  it("projet sans tableau de messages", async () => {
    stub({ ...DONNEES, tableau: null, categories: [], messages: [] });
    renderPage("/projets/7/messages");
    expect(await screen.findByText("Ce projet n'a pas de tableau de messages.")).toBeInTheDocument();
    expect(screen.queryByRole("link", { name: /Nouveau message/ })).not.toBeInTheDocument();
  });

  it("erreur : « Réessayer » recharge et rend le focus au titre", async () => {
    stub(500);
    renderPage("/projets/7/messages");
    const reessayer = await screen.findByRole("button", { name: "Réessayer" }, { timeout: 5000 });
    fireEvent.click(reessayer);
    const titre = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    await waitFor(() => expect(titre).toHaveFocus());
    expect(screen.getByRole("link", { name: "Plantation samedi" })).toBeInTheDocument();
  });

  it("projet introuvable ou fermé : le dit, sans réessayer", async () => {
    stub(404);
    renderPage("/projets/7/messages");
    expect(await screen.findByText(/Ce projet est introuvable, ou tu n'y as pas accès./)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Réessayer" })).not.toBeInTheDocument();
  });

  it("identifiant invalide : introuvable, sans appel", async () => {
    const appels = stub();
    renderPage("/projets/abc/messages");
    expect(await screen.findByText(/Ce projet est introuvable/)).toBeInTheDocument();
    expect(appels.some((u) => u.includes("/messages"))).toBe(false);
  });
});
