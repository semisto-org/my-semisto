import type { Mock } from "vitest";
import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { PageModele } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";

// La page d'un modèle de projet : lecture, nouvelle liste, nouvelle tâche, nom. Personnes fictives.

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const MODELE: PageModele = {
  id: 20, name: "Plantation type", status: "active",
  tools: [{ kind: "todoset", name: "Tâches" }],
  description_html: "<p>Les étapes d'une plantation.</p>", description_editable: false, description_source_html: null,
  todoset_id: 500,
  listes: [{ id: 600, title: "Avant", todos: [{ id: 700, title: "Commander les plants" }] }],
};

function stub(role = "admin", modele: unknown = MODELE, statut = 200) {
  const appels: { url: string; method: string; body?: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url === "/api/v1/hub_settings/templates/20" && method === "GET") return statut === 200 ? ok({ template: modele }) : ok({ error: { code: "not_found" } }, statut);
      return ok({}, 201);
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/hub/settings/templates/20"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Page d'un modèle de projet", () => {
  it("un membre non admin voit l'accès réservé et rien n'est chargé", async () => {
    const appels = stub("member");
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/hub_settings/templates/20"))).toBe(false);
  });

  it("un modèle inconnu dit « Modèle introuvable »", async () => {
    stub("admin", MODELE, 404);
    renderPage();
    expect(await screen.findByRole("heading", { name: "Modèle introuvable" })).toBeInTheDocument();
  });

  it("montre le nom, la description, les outils, les listes et leurs tâches", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Plantation type" })).toBeInTheDocument();
    expect(screen.getByText("Les étapes d'une plantation.")).toBeInTheDocument();
    expect(screen.getByRole("heading", { level: 3, name: "Avant" })).toBeInTheDocument();
    expect(screen.getByText("Commander les plants")).toBeInTheDocument();
    expect(screen.getByRole("link", { name: "Modèles de projet" }).getAttribute("href")).toBe("/hub/settings/templates");
  });

  it("ajoute une liste au todoset du modèle, et refuse un nom vide sur le champ", async () => {
    const appels = stub();
    renderPage();
    const champ = await screen.findByLabelText("Nom de la nouvelle liste");
    fireEvent.click(screen.getByRole("button", { name: "Nouvelle liste" }));
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(await screen.findByText("Donne un nom à la liste.")).toBeInTheDocument();
    fireEvent.change(champ, { target: { value: "Après" } });
    fireEvent.click(screen.getByRole("button", { name: "Nouvelle liste" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST" && a.url === "/api/v1/todosets/500/todolists")?.body).toEqual({ title: "Après" }));
  });

  it("ajoute une tâche à une liste", async () => {
    const appels = stub();
    renderPage();
    const champ = await screen.findByLabelText("Nouvelle tâche");
    fireEvent.change(champ, { target: { value: "Préparer le sol" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    await waitFor(() => expect(appels.find((a) => a.method === "POST" && a.url === "/api/v1/todolists/600/todos")?.body).toEqual({ title: "Préparer le sol" }));
  });

  it("renomme le modèle", async () => {
    const appels = stub();
    renderPage();
    const nom = await screen.findByLabelText("Nom du modèle");
    fireEvent.change(nom, { target: { value: "Plantation d'automne" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.find((a) => a.method === "PATCH" && a.url === "/api/v1/hub_settings/templates/20")?.body).toEqual({ name: "Plantation d'automne" }));
  });

  // Une écriture lente : un second envoi (Entrée tenue, double clic) ne repart pas.
  it("un second envoi pendant l'écriture est ignoré : une liste, une tâche, un renommage, une seule requête chacun", async () => {
    const appels = stub();
    const normal = (globalThis.fetch as unknown as Mock<typeof fetch>).getMockImplementation()!;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        const methode = init?.method ?? "GET";
        if (methode === "GET") return normal(url, init);
        appels.push({ url, method: methode, body: init?.body ? JSON.parse(String(init.body)) : undefined });
        return new Promise<Response>(() => {});
      }),
    );
    renderPage();
    const ecritures = () => appels.filter((a) => a.method !== "GET");

    const liste = await screen.findByLabelText("Nom de la nouvelle liste");
    fireEvent.change(liste, { target: { value: "Après" } });
    fireEvent.submit(liste.closest("form")!);
    await waitFor(() => expect(screen.getByRole("button", { name: "Nouvelle liste" })).toHaveAttribute("aria-disabled", "true"));
    fireEvent.submit(liste.closest("form")!);
    await waitFor(() => expect(ecritures().filter((a) => a.url.endsWith("/todosets/500/todolists"))).toHaveLength(1));

    const tache = screen.getByLabelText("Nouvelle tâche");
    fireEvent.change(tache, { target: { value: "Préparer le sol" } });
    fireEvent.submit(tache.closest("form")!);
    await waitFor(() => expect(screen.getByRole("button", { name: "Ajouter la tâche" })).toHaveAttribute("aria-disabled", "true"));
    fireEvent.submit(tache.closest("form")!);
    await waitFor(() => expect(ecritures().filter((a) => a.url.endsWith("/todolists/600/todos"))).toHaveLength(1));

    const nom = screen.getByLabelText("Nom du modèle");
    fireEvent.change(nom, { target: { value: "Plantation d'automne" } });
    fireEvent.submit(nom.closest("form")!);
    await waitFor(() => expect(screen.getByRole("button", { name: "Enregistrer" })).toHaveAttribute("aria-disabled", "true"));
    fireEvent.submit(nom.closest("form")!);
    await waitFor(() => expect(ecritures().filter((a) => a.url.endsWith("/hub_settings/templates/20"))).toHaveLength(1));
    await new Promise((r) => setTimeout(r, 50));
    expect(ecritures()).toHaveLength(3);
  });
});
