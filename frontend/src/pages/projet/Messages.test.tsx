import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, renderHook, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { useMessagesDuProjet, type MessageDuTableau, type MessagesDuProjet } from "../../api/projectMessages";
import { repondreSommaireVide } from "../../test/sommaireVide";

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
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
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
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (echecs > 0 && typeof reponse === "number") {
        echecs -= reponse < 500 ? 0 : 1;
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

  const statut = () => document.querySelector('p.sr-only[role="status"]');

  it("en-tête, onglets entre écrans v2, épinglés en tête, lignes étirées vers la page v2 du message", async () => {
    const appels = stub();
    renderPage("/projets/7/messages");
    const titre = await screen.findByRole("heading", { level: 1, name: "Forêt comestible d'Erpent" });
    expect(appels.some((u) => u.endsWith("/api/v1/my/projects/7/messages"))).toBe(true);
    expect(within(titre.closest("header")!).getByRole("link", { name: "Projets" })).toHaveAttribute("href", "/projets");

    const nav = screen.getByRole("navigation", { name: "Outils du projet" });
    expect(within(nav).getByRole("link", { name: "Messages" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Accueil du projet" })).toHaveAttribute("href", "/projets/7");
    expect(within(nav).getByRole("link", { name: "Tâches" })).toHaveAttribute("href", "/projets/7/taches");
    expect(within(nav).getByRole("link", { name: "Documents" })).toHaveAttribute("href", "/projets/7/documents");
    // « Activité » suit l'accueil, sa place en v1 ; ce n'est pas la page courante.
    const activite = within(nav).getByRole("link", { name: "Activité" });
    expect(activite).toHaveAttribute("href", "/projets/7/activite");
    expect(activite).not.toHaveAttribute("aria-current");
    expect(within(nav).getAllByRole("link").map((l) => l.textContent).slice(0, 2)).toEqual(["Accueil du projet", "Activité"]);
    expect(within(nav).queryByRole("link", { name: "Ouvrir dans l'ancienne version" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Ouvrir dans l'ancienne version" })).toHaveAttribute("href", "/ouvrir/recording/72");
    expect(screen.getByRole("link", { name: /Nouveau message/ })).toHaveAttribute("href", "/projets/7/messages/nouveau");

    const epingles = screen.getByRole("region", { name: "Épinglés" });
    expect(within(epingles).getByRole("link", { name: "Règles du chantier" })).toHaveAttribute("href", "/projets/7/messages/101");

    const lien = screen.getByRole("link", { name: /^Plantation samedi\s*\(non lu\)$/ });
    const plantation = lien.closest("li")!;
    expect(within(plantation).getByText("📢 Annonce")).toBeInTheDocument();
    expect(within(plantation).getByText("On commence à 9 h au verger.")).toBeInTheDocument();
    expect(within(plantation).getByText("3 commentaires")).toBeInTheDocument();
    expect(within(plantation).getByText(/Julie Exemple/)).toBeInTheDocument();
    expect(within(plantation).getByText("20 nov. 2026")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Qui a la clé ?" }).closest("li")).toHaveTextContent("1 commentaire");
    expect(statut()?.textContent).toBe("");
  });

  it("le filtre par catégorie réduit la liste et l'annonce, « Tous les messages » aussi", async () => {
    stub();
    renderPage("/projets/7/messages");
    const filtre = await screen.findByRole("button", { name: "👋 Question" });
    fireEvent.click(filtre);
    expect(filtre).toHaveAttribute("aria-pressed", "true");
    expect(screen.queryByRole("link", { name: /Plantation samedi/ })).not.toBeInTheDocument();
    expect(screen.queryByRole("region", { name: "Épinglés" })).not.toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Qui a la clé ?" })).toBeInTheDocument();
    expect(statut()?.textContent).toBe("1 message dans 👋 Question.");

    fireEvent.click(screen.getByRole("button", { name: "Tous les messages" }));
    expect(screen.getByRole("link", { name: /Plantation samedi/ })).toBeInTheDocument();
    expect(statut()?.textContent).toBe("Tous les messages : 3 messages.");
  });

  it("une catégorie vide, entrée par l'URL : état vide, puis retour à tous avec le focus sur « Tous les messages »", async () => {
    stub({ ...DONNEES, messages: [message(103, "Qui a la clé ?", { category: QUESTION })] });
    renderPage("/projets/7/messages?categorie=10");
    expect(await screen.findByText("Aucun message dans cette catégorie.")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "📢 Annonce" })).toHaveAttribute("aria-pressed", "true");
    expect(statut()?.textContent).toBe("");
    fireEvent.click(screen.getByRole("button", { name: "Voir tous les messages" }));
    expect(screen.getByRole("link", { name: "Qui a la clé ?" })).toBeInTheDocument();
    const tous = screen.getByRole("button", { name: "Tous les messages" });
    expect(tous).toHaveAttribute("aria-pressed", "true");
    await waitFor(() => expect(tous).toHaveFocus());
    expect(statut()?.textContent).toBe("Tous les messages : 1 message.");
  });

  it("Continuer la rédaction : mes brouillons du tableau, repris dans le composeur v2", async () => {
    stub({
      ...DONNEES,
      brouillons: [
        { id: 5, title: "Compte rendu", publish_at: "2026-12-03T08:00:00Z", extrait: "Première version" },
        { id: 6, title: null, publish_at: null, extrait: null },
      ],
    });
    renderPage("/projets/7/messages");
    const bloc = await screen.findByRole("region", { name: "Continuer la rédaction…" });
    expect(within(bloc).getByRole("link", { name: "Compte rendu" })).toHaveAttribute("href", "/projets/7/messages/nouveau?tableau=72&brouillon=5");
    expect(within(bloc).getByText(/Publication le 3 déc/)).toBeInTheDocument();
    expect(within(bloc).getByText("Première version")).toBeInTheDocument();
    expect(within(bloc).getByRole("link", { name: "Brouillon sans titre" })).toHaveAttribute("href", "/projets/7/messages/nouveau?tableau=72&brouillon=6");
    expect(within(bloc).getByRole("link", { name: "Compte rendu" })).toHaveAccessibleDescription("Première version");
  });

  it("plusieurs tableaux : un onglet par tableau, `?tableau=` choisit celui affiché", async () => {
    const appels = stub({
      ...DONNEES,
      tableaux: [{ id: 72, title: "Tableau de messages" }, { id: 73, title: "Annonces" }],
      tableau: { id: 73, title: "Annonces" },
    });
    renderPage("/projets/7/messages?tableau=73");
    const nav = await screen.findByRole("navigation", { name: "Outils du projet" });
    expect(appels.some((u) => u.endsWith("/my/projects/7/messages?tableau=73"))).toBe(true);
    expect(within(nav).getByRole("link", { name: "Tableau de messages" })).toHaveAttribute("href", "/projets/7/messages");
    expect(within(nav).getByRole("link", { name: "Tableau de messages" })).not.toHaveAttribute("aria-current");
    expect(within(nav).getByRole("link", { name: "Annonces" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Annonces" })).toHaveAttribute("href", "/projets/7/messages?tableau=73");
    expect(screen.getByRole("link", { name: /Nouveau message/ })).toHaveAttribute("href", "/projets/7/messages/nouveau?tableau=73");
  });

  it("lecture seule : pas de « Nouveau message »", async () => {
    stub({ ...DONNEES, projet: { ...DONNEES.projet, writable: false } });
    renderPage("/projets/7/messages");
    await screen.findByRole("link", { name: /Plantation samedi/ });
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
    stub({ ...DONNEES, tableaux: [], tableau: null, categories: [], messages: [] });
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
    expect(screen.getByRole("link", { name: /Plantation samedi/ })).toBeInTheDocument();
  });

  for (const code of [404, 403]) {
    it(`projet introuvable ou fermé (${code}) : le dit, sans réessayer`, async () => {
      stub(code);
      renderPage("/projets/7/messages");
      expect(await screen.findByText(/Ce projet est introuvable, ou tu n'y as pas accès./)).toBeInTheDocument();
      expect(screen.queryByRole("button", { name: "Réessayer" })).not.toBeInTheDocument();
    });
  }

  it("identifiant invalide : introuvable, sans appel", async () => {
    const appels = stub();
    renderPage("/projets/abc/messages");
    expect(await screen.findByText(/Ce projet est introuvable/)).toBeInTheDocument();
    expect(appels.some((u) => u.includes("/messages"))).toBe(false);
  });

  // Changer de tableau est une navigation, que ce banc n'emprunte pas (Node 24
  // et jsdom). On prouve le mécanisme dont l'écran dépend : pendant le
  // chargement du tableau suivant, les données du précédent restent là, si
  // bien que l'en-tête et les onglets restent montés et l'onglet activé garde
  // le focus ; l'annonce, elle, se tait tant que `isPlaceholderData`.
  it("changer de tableau garde les données affichées le temps de charger le suivant", async () => {
    let libere: () => void = () => {};
    const attente = new Promise<void>((r) => (libere = r));
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation(async (url: string) => {
        const second = url.includes("tableau=73");
        if (second) await attente;
        const corps = second ? { ...DONNEES, tableau: { id: 73, title: "Annonces" }, messages: [] } : DONNEES;
        return new Response(JSON.stringify({ project_messages: corps }), { status: 200 });
      }),
    );
    const client = makeQueryClient();
    const { result, rerender } = renderHook(({ tableau }: { tableau: string | null }) => useMessagesDuProjet(7, tableau), {
      initialProps: { tableau: null as string | null },
      wrapper: ({ children }) => <QueryClientProvider client={client}>{children}</QueryClientProvider>,
    });
    await waitFor(() => expect(result.current.data?.tableau?.id).toBe(72));

    rerender({ tableau: "73" });
    expect(result.current.data?.tableau?.id).toBe(72);
    expect(result.current.isPlaceholderData).toBe(true);

    libere();
    await waitFor(() => expect(result.current.data?.tableau?.id).toBe(73));
    expect(result.current.isPlaceholderData).toBe(false);
  });
});
