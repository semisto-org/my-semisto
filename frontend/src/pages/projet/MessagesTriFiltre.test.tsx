import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { MessagesDuProjet } from "../../api/projectMessages";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const base = (extra: Partial<MessagesDuProjet["projet"]> = {}): MessagesDuProjet => ({
  projet: { id: 7, name: "Verger d'Erpent", hub_id: 1, archived: false, writable: true, ...extra },
  outils: { taches: 70, documents: 71 },
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
  categories: [{ id: 10, label: "📢 Annonce" }],
  messages: [
    { id: 101, title: "Plantation samedi", category: null, auteur: { id: 2, name: "Julie Exemple" }, created_at: "2026-11-20T10:00:00Z", extrait: null, commentaires: 0, epingle: false, lu: true },
  ],
});

// Le serveur filtre et trie : le stub répond selon `q` et `tri` de l'adresse.
function stub(donnees: MessagesDuProjet = base()) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const q = new URL(url, "http://x").searchParams.get("q");
      const reponse = q === "introuvable" ? { ...donnees, messages: [] } : donnees;
      return Promise.resolve(new Response(JSON.stringify({ project_messages: reponse }), { status: 200 }));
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

describe("Messages d'un projet : tri, filtre, catégories", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tri se lit dans l'adresse, part au serveur, et le défaut n'est pas envoyé", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/messages?tri=latest_comment");
    const tri = (await screen.findByLabelText("Trier par")) as HTMLSelectElement;
    expect(tri.value).toBe("latest_comment");
    expect(Array.from(tri.options).map((o) => o.textContent)).toEqual(["Message le plus récent", "Dernier commentaire", "Alphabétique (A–Z)"]);
    expect(appels.some((u) => u.endsWith("/api/v1/my/projects/7/messages?tri=latest_comment"))).toBe(true);

    fireEvent.change(tri, { target: { value: "alpha" } });
    await waitFor(() => expect(router.state.location.search).toBe("?tri=alpha"));
    await waitFor(() => expect(appels.some((u) => u.endsWith("messages?tri=alpha"))).toBe(true));
    expect(document.querySelector('p.sr-only[role="status"]')?.textContent).toBe("Tous les messages : 1 message.");

    fireEvent.change(tri, { target: { value: "newest" } });
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(appels.filter((u) => u.endsWith("/api/v1/my/projects/7/messages")).length).toBeGreaterThan(0));
  });

  it("Filtrer… : la frappe pose ?q= (remplacé), le serveur filtre, l'état vide propose d'effacer", async () => {
    const appels = stub();
    const router = renderPage("/projets/7/messages?tableau=72");
    const champ = await screen.findByRole("searchbox", { name: "Filtrer les messages" });
    fireEvent.change(champ, { target: { value: "introuvable" } });
    await waitFor(() => expect(router.state.location.search).toBe("?tableau=72&q=introuvable"));
    await waitFor(() => expect(appels.some((u) => u.includes("q=introuvable"))).toBe(true));
    expect(await screen.findByText("Aucun message ne correspond à « introuvable ».")).toBeInTheDocument();
    await waitFor(() => expect(document.querySelector('p.sr-only[role="status"]')?.textContent).toBe("Aucun message pour « introuvable »."));

    fireEvent.click(screen.getByRole("button", { name: "Effacer le filtre" }));
    await waitFor(() => expect(router.state.location.search).toBe("?tableau=72"));
    expect((champ as HTMLInputElement).value).toBe("");
    await waitFor(() => expect(champ).toHaveFocus());
    expect(await screen.findByRole("link", { name: "Plantation samedi" })).toBeInTheDocument();
  });

  it("« Modifier les catégories… » mène à l'écran des catégories du tableau, offert à qui écrit", async () => {
    stub();
    renderPage("/projets/7/messages?tableau=72");
    const lien = await screen.findByRole("link", { name: "Modifier les catégories…" });
    expect(lien).toHaveAttribute("href", "/projets/7/messages/categories?tableau=72");
    cleanup();
    stub(base({ writable: false }));
    renderPage("/projets/7/messages");
    await screen.findByRole("heading", { level: 1, name: "Verger d'Erpent" });
    await screen.findByRole("group", { name: "Catégories" });
    expect(screen.queryByRole("link", { name: "Modifier les catégories…" })).toBeNull();
  });
});
