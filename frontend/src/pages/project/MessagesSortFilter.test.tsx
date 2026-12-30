import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ProjectMessages } from "../../api/projectMessages";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const base = (extra: Partial<ProjectMessages["projet"]> = {}): ProjectMessages => ({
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

// Le serveur filtre : le stub répond selon `q` de l'adresse (tri = défaut serveur).
function stub(data: ProjectMessages = base()) {
  const calls: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      calls.push(url);
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const q = new URL(url, "http://x").searchParams.get("q");
      const answer = q === "introuvable" ? { ...data, messages: [] } : data;
      return Promise.resolve(new Response(JSON.stringify({ project_messages: answer }), { status: 200 }));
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

describe("Messages d'un projet : filtre, catégories", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("pas de « Trier par » : le défaut (message le plus récent) part sans ?sort=", async () => {
    const calls = stub();
    renderPage("/projects/7/messages");
    expect(await screen.findByRole("searchbox", { name: "Filtrer les messages" })).toBeInTheDocument();
    expect(screen.queryByLabelText("Trier par")).toBeNull();
    expect(screen.queryByText("Trier par")).toBeNull();
    expect(screen.queryByRole("option", { name: "Message le plus récent" })).toBeNull();
    await waitFor(() => expect(calls.some((u) => u.endsWith("/api/v1/my/projects/7/messages"))).toBe(true));
    expect(calls.some((u) => u.includes("sort="))).toBe(false);
  });

  it("Filtrer… : la frappe pose ?q= (remplacé), le serveur filtre, l'état vide propose d'effacer", async () => {
    const calls = stub();
    const router = renderPage("/projects/7/messages?board=72");
    const field = await screen.findByRole("searchbox", { name: "Filtrer les messages" });
    fireEvent.change(field, { target: { value: "introuvable" } });
    await waitFor(() => expect(router.state.location.search).toBe("?board=72&q=introuvable"));
    await waitFor(() => expect(calls.some((u) => u.includes("q=introuvable"))).toBe(true));
    expect(await screen.findByText("Aucun message ne correspond à « introuvable ».")).toBeInTheDocument();
    await waitFor(() => expect(document.querySelector('p.sr-only[role="status"]')?.textContent).toBe("Aucun message pour « introuvable »."));

    fireEvent.click(screen.getByRole("button", { name: "Effacer le filtre" }));
    await waitFor(() => expect(router.state.location.search).toBe("?board=72"));
    expect((field as HTMLInputElement).value).toBe("");
    await waitFor(() => expect(field).toHaveFocus());
    expect(await screen.findByRole("link", { name: "Plantation samedi" })).toBeInTheDocument();
  });

  it("« Modifier les catégories… » mène à l'écran des catégories du tableau, offert à qui écrit", async () => {
    stub();
    renderPage("/projects/7/messages?board=72");
    const link = await screen.findByRole("link", { name: "Modifier les catégories…" });
    expect(link).toHaveAttribute("href", "/projects/7/messages/categories?board=72");
    cleanup();
    stub(base({ writable: false }));
    renderPage("/projects/7/messages");
    await screen.findByRole("heading", { level: 1, name: "Verger d'Erpent" });
    await screen.findByRole("group", { name: "Catégories" });
    expect(screen.queryByRole("link", { name: "Modifier les catégories…" })).toBeNull();
  });
});
