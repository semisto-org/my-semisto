import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TableCategory, ProjectMessages } from "../../api/projectMessages";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const cat = (id: number, name: string, emoji: string | null, position: number): TableCategory => ({ id, name, emoji, position, label: [emoji, name].filter(Boolean).join(" ") });

const messages = (writable: boolean): ProjectMessages => ({
  projet: { id: 7, name: "Verger d'Erpent", hub_id: 1, archived: false, writable },
  outils: { taches: null, documents: null },
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
  categories: [],
  messages: [],
});

function stub({ writable = true, refus: refusal }: { writable?: boolean; refus?: { statut: number; corps: unknown } } = {}) {
  const calls: { methode: string; url: string; corps: unknown; hub: string | null }[] = [];
  let list = [cat(10, "Annonce", "📢", 0), cat(11, "Question", "👋", 1)];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      const body = init?.body ? JSON.parse(String(init.body)) : undefined;
      calls.push({ methode: method, url, corps: body, hub: new Headers(init?.headers).get("X-Hub-Id") });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url.includes("/my/projects/7/messages")) return Promise.resolve(new Response(JSON.stringify({ project_messages: messages(writable) }), { status: 200 }));
      if (method !== "GET" && refusal) return Promise.resolve(new Response(JSON.stringify(refusal.corps), { status: refusal.statut }));
      const m = url.match(/\/message_boards\/72\/categories(?:\/(\d+))?$/);
      if (m) {
        if (method === "POST") list = [...list, cat(12, body.name, body.emoji || null, 2)];
        if (method === "PATCH") list = list.map((c) => (c.id === Number(m[1]) ? cat(c.id, body.name, body.emoji || null, c.position) : c));
        if (method === "DELETE") list = list.filter((c) => c.id !== Number(m[1]));
        if (method === "DELETE") return Promise.resolve(new Response(null, { status: 204 }));
        return Promise.resolve(new Response(JSON.stringify({ categories: list, category: list[list.length - 1] }), { status: method === "POST" ? 201 : 200 }));
      }
      return Promise.resolve(new Response("{}", { status: 404 }));
    }),
  );
  return calls;
}

function renderPage(entry = "/projects/7/messages/categories?board=72") {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

describe("Modifier les catégories d'un tableau de messages", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("liste les catégories du tableau et revient au tableau demandé", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Modifier les catégories" })).toBeInTheDocument();
    const rows = await screen.findAllByTestId("category-row");
    expect(rows).toHaveLength(2);
    expect(within(rows[0]!).getByLabelText("Nom de la catégorie Annonce")).toHaveValue("Annonce");
    expect(within(rows[0]!).getByLabelText("Emoji de la catégorie Annonce")).toHaveValue("📢");
    expect(screen.getByRole("link", { name: /Tableau de messages/ })).toHaveAttribute("href", "/projects/7/messages?board=72");
  });

  it("renomme (nom et emoji) et ajoute en fin de liste, par l'API des catégories du tableau", async () => {
    const calls = stub();
    renderPage();
    const name = await screen.findByLabelText("Nom de la catégorie Question");
    fireEvent.change(name, { target: { value: "Demande" } });
    fireEvent.click(within(name.closest("li")!).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(calls.some((a) => a.methode === "PATCH" && a.url.endsWith("/message_boards/72/categories/11"))).toBe(true));
    expect(calls.find((a) => a.methode === "PATCH")?.corps).toEqual({ name: "Demande", emoji: "👋" });
    expect(await screen.findByLabelText("Nom de la catégorie Demande")).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Nom de la nouvelle catégorie"), { target: { value: "Idée" } });
    fireEvent.change(screen.getByLabelText("Emoji de la nouvelle catégorie"), { target: { value: "💡" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(calls.some((a) => a.methode === "POST")).toBe(true));
    expect(calls.find((a) => a.methode === "POST")?.corps).toEqual({ name: "Idée", emoji: "💡" });
    expect(await screen.findByLabelText("Nom de la catégorie Idée")).toBeInTheDocument();
    await waitFor(() => expect(screen.getByLabelText("Nom de la nouvelle catégorie")).toHaveFocus());
  });

  it("un nom vide n'est pas envoyé : l'erreur est rattachée au champ, qui prend le focus", async () => {
    const calls = stub();
    renderPage();
    await screen.findAllByTestId("category-row");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    const field = screen.getByLabelText("Nom de la nouvelle catégorie");
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveFocus();
    expect(screen.getByRole("alert")).toHaveTextContent("Écris le nom de la catégorie.");
    expect(calls.some((a) => a.methode === "POST")).toBe(false);
  });

  it("supprimer demande confirmation, détache les messages et rend le focus à la voisine", async () => {
    const calls = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la catégorie Annonce" }));
    const group = screen.getByRole("group", { name: /Supprimer « Annonce »/ });
    expect(group).toHaveTextContent("Ses messages restent, sans catégorie.");
    expect(calls.some((a) => a.methode === "DELETE")).toBe(false);
    fireEvent.click(within(group).getByRole("button", { name: "Supprimer « Annonce »" }));
    await waitFor(() => expect(calls.some((a) => a.methode === "DELETE" && a.url.endsWith("/categories/10"))).toBe(true));
    await waitFor(() => expect(screen.queryByLabelText("Nom de la catégorie Annonce")).toBeNull());
    await waitFor(() => expect(screen.getByLabelText("Nom de la catégorie Question")).toHaveFocus());
  });

  it("un doublon refusé par le serveur se lit sous le champ", async () => {
    stub({ refus: { statut: 422, corps: { error: { code: "validation_failed", details: ["Nom a déjà été pris"] } } } });
    renderPage();
    fireEvent.change(await screen.findByLabelText("Nom de la nouvelle catégorie"), { target: { value: "Annonce" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    expect(await screen.findByRole("alert")).toHaveTextContent("Nom a déjà été pris");
    expect(screen.getByLabelText("Nom de la nouvelle catégorie")).toHaveAttribute("aria-invalid", "true");
  });

  it.each([
    [403, { error: { code: "read_only_project" } }, "Tu lis ce projet sans pouvoir y écrire."],
    [403, { error: { code: "category_reserved" } }, "La catégorie « Nouvelles du mois » est réservée aux admins du hub."],
    [500, { error: { code: "internal_error" } }, "Ça n'a pas pu être enregistré. Réessaie."],
  ])("une suppression refusée (%i) se lit, est rattachée au bouton « Supprimer » et lui rend le focus", async (status, body, text) => {
    const calls = stub({ refus: { statut: status, corps: body } });
    renderPage();
    const button = await screen.findByRole("button", { name: "Supprimer la catégorie Annonce" });
    fireEvent.click(button);
    fireEvent.click(within(screen.getByRole("group", { name: /Supprimer « Annonce »/ })).getByRole("button", { name: "Supprimer « Annonce »" }));
    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent(text);
    expect(calls.some((a) => a.methode === "DELETE" && a.url.endsWith("/categories/10"))).toBe(true);
    await waitFor(() => expect(button).toHaveFocus());
    expect(button).toHaveAttribute("aria-describedby", alert.id);
    // La catégorie est toujours là, et son champ de nom n'est pas marqué en erreur.
    expect(screen.getByLabelText("Nom de la catégorie Annonce")).not.toHaveAttribute("aria-invalid");
  });

  it("un projet lu sans écriture montre les catégories sans geste", async () => {
    stub({ writable: false });
    renderPage();
    await screen.findAllByTestId("category-row");
    expect(screen.getByText(/sans pouvoir y écrire/)).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Renommer" })).toBeNull();
    expect(screen.queryByRole("button", { name: "Ajouter" })).toBeNull();
    expect(screen.getByLabelText("Nom de la catégorie Annonce")).toHaveAttribute("readonly");
  });
});
