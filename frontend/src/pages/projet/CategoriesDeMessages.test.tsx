import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { CategorieDuTableau, MessagesDuProjet } from "../../api/projectMessages";
import { repondreSommaireVide } from "../../test/sommaireVide";

const ME = {
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants: [],
  },
};

const cat = (id: number, name: string, emoji: string | null, position: number): CategorieDuTableau => ({ id, name, emoji, position, label: [emoji, name].filter(Boolean).join(" ") });

const messages = (writable: boolean): MessagesDuProjet => ({
  projet: { id: 7, name: "Verger d'Erpent", hub_id: 1, archived: false, writable },
  outils: { taches: null, documents: null },
  tableaux: [{ id: 72, title: "Tableau de messages" }],
  tableau: { id: 72, title: "Tableau de messages" },
  brouillons: [],
  categories: [],
  messages: [],
});

function stub({ writable = true, refus }: { writable?: boolean; refus?: { statut: number; corps: unknown } } = {}) {
  const appels: { methode: string; url: string; corps: unknown; hub: string | null }[] = [];
  let liste = [cat(10, "Annonce", "📢", 0), cat(11, "Question", "👋", 1)];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const methode = init?.method ?? "GET";
      const corps = init?.body ? JSON.parse(String(init.body)) : undefined;
      appels.push({ methode, url, corps, hub: new Headers(init?.headers).get("X-Hub-Id") });
      if (url.endsWith("/me")) return Promise.resolve(new Response(JSON.stringify(ME), { status: 200 }));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/projects/7/messages")) return Promise.resolve(new Response(JSON.stringify({ project_messages: messages(writable) }), { status: 200 }));
      if (methode !== "GET" && refus) return Promise.resolve(new Response(JSON.stringify(refus.corps), { status: refus.statut }));
      const m = url.match(/\/message_boards\/72\/categories(?:\/(\d+))?$/);
      if (m) {
        if (methode === "POST") liste = [...liste, cat(12, corps.name, corps.emoji || null, 2)];
        if (methode === "PATCH") liste = liste.map((c) => (c.id === Number(m[1]) ? cat(c.id, corps.name, corps.emoji || null, c.position) : c));
        if (methode === "DELETE") liste = liste.filter((c) => c.id !== Number(m[1]));
        if (methode === "DELETE") return Promise.resolve(new Response(null, { status: 204 }));
        return Promise.resolve(new Response(JSON.stringify({ categories: liste, category: liste[liste.length - 1] }), { status: methode === "POST" ? 201 : 200 }));
      }
      return Promise.resolve(new Response("{}", { status: 404 }));
    }),
  );
  return appels;
}

function renderPage(entree = "/projects/7/messages/categories?tableau=72") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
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
    const lignes = await screen.findAllByTestId("category-row");
    expect(lignes).toHaveLength(2);
    expect(within(lignes[0]!).getByLabelText("Nom de la catégorie Annonce")).toHaveValue("Annonce");
    expect(within(lignes[0]!).getByLabelText("Emoji de la catégorie Annonce")).toHaveValue("📢");
    expect(screen.getByRole("link", { name: /Tableau de messages/ })).toHaveAttribute("href", "/projects/7/messages?tableau=72");
  });

  it("renomme (nom et emoji) et ajoute en fin de liste, par l'API des catégories du tableau", async () => {
    const appels = stub();
    renderPage();
    const nom = await screen.findByLabelText("Nom de la catégorie Question");
    fireEvent.change(nom, { target: { value: "Demande" } });
    fireEvent.click(within(nom.closest("li")!).getByRole("button", { name: "Renommer" }));
    await waitFor(() => expect(appels.some((a) => a.methode === "PATCH" && a.url.endsWith("/message_boards/72/categories/11"))).toBe(true));
    expect(appels.find((a) => a.methode === "PATCH")?.corps).toEqual({ name: "Demande", emoji: "👋" });
    expect(await screen.findByLabelText("Nom de la catégorie Demande")).toBeInTheDocument();

    fireEvent.change(screen.getByLabelText("Nom de la nouvelle catégorie"), { target: { value: "Idée" } });
    fireEvent.change(screen.getByLabelText("Emoji de la nouvelle catégorie"), { target: { value: "💡" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    await waitFor(() => expect(appels.some((a) => a.methode === "POST")).toBe(true));
    expect(appels.find((a) => a.methode === "POST")?.corps).toEqual({ name: "Idée", emoji: "💡" });
    expect(await screen.findByLabelText("Nom de la catégorie Idée")).toBeInTheDocument();
    await waitFor(() => expect(screen.getByLabelText("Nom de la nouvelle catégorie")).toHaveFocus());
  });

  it("un nom vide n'est pas envoyé : l'erreur est rattachée au champ, qui prend le focus", async () => {
    const appels = stub();
    renderPage();
    await screen.findAllByTestId("category-row");
    fireEvent.click(screen.getByRole("button", { name: "Ajouter" }));
    const champ = screen.getByLabelText("Nom de la nouvelle catégorie");
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveFocus();
    expect(screen.getByRole("alert")).toHaveTextContent("Écris le nom de la catégorie.");
    expect(appels.some((a) => a.methode === "POST")).toBe(false);
  });

  it("supprimer demande confirmation, détache les messages et rend le focus à la voisine", async () => {
    const appels = stub();
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Supprimer la catégorie Annonce" }));
    const groupe = screen.getByRole("group", { name: /Supprimer « Annonce »/ });
    expect(groupe).toHaveTextContent("Ses messages restent, sans catégorie.");
    expect(appels.some((a) => a.methode === "DELETE")).toBe(false);
    fireEvent.click(within(groupe).getByRole("button", { name: "Supprimer « Annonce »" }));
    await waitFor(() => expect(appels.some((a) => a.methode === "DELETE" && a.url.endsWith("/categories/10"))).toBe(true));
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
  ])("une suppression refusée (%i) se lit, est rattachée au bouton « Supprimer » et lui rend le focus", async (statut, corps, texte) => {
    const appels = stub({ refus: { statut, corps } });
    renderPage();
    const bouton = await screen.findByRole("button", { name: "Supprimer la catégorie Annonce" });
    fireEvent.click(bouton);
    fireEvent.click(within(screen.getByRole("group", { name: /Supprimer « Annonce »/ })).getByRole("button", { name: "Supprimer « Annonce »" }));
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent(texte);
    expect(appels.some((a) => a.methode === "DELETE" && a.url.endsWith("/categories/10"))).toBe(true);
    await waitFor(() => expect(bouton).toHaveFocus());
    expect(bouton).toHaveAttribute("aria-describedby", alerte.id);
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
