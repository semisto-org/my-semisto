import type { Mock } from "vitest";
import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { TemplatePage } from "../../api/hubSettingsScreens";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// La page d'un modèle de projet : lecture, nouvelle liste, nouvelle tâche, nom. Personnes fictives.

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const TEMPLATE: TemplatePage = {
  id: 20, name: "Plantation type", status: "active",
  tools: [{ kind: "todoset", name: "Tâches" }],
  description_html: "<p>Les étapes d'une plantation.</p>", description_editable: false, description_source_html: null,
  todoset_id: 500,
  listes: [{ id: 600, title: "Avant", todos: [{ id: 700, title: "Commander les plants" }] }],
};

function stub(role = "admin", template: unknown = TEMPLATE, status = 200) {
  const calls: { url: string; method: string; body?: unknown }[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (url === "/api/v1/hub_settings/templates/20" && method === "GET") return status === 200 ? ok({ template: template }) : ok({ error: { code: "not_found" } }, status);
      return ok({}, 201);
    }),
  );
  return calls;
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
    const calls = stub("member");
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
    expect(calls.some((a) => a.url.includes("/hub_settings/templates/20"))).toBe(false);
  });

  it("un modèle inconnu dit « Modèle introuvable »", async () => {
    stub("admin", TEMPLATE, 404);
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
    const calls = stub();
    renderPage();
    const field = await screen.findByLabelText("Nom de la nouvelle liste");
    fireEvent.click(screen.getByRole("button", { name: "Nouvelle liste" }));
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(await screen.findByText("Donne un nom à la liste.")).toBeInTheDocument();
    fireEvent.change(field, { target: { value: "Après" } });
    fireEvent.click(screen.getByRole("button", { name: "Nouvelle liste" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url === "/api/v1/todosets/500/todolists")?.body).toEqual({ title: "Après" }));
  });

  it("ajoute une tâche à une liste", async () => {
    const calls = stub();
    renderPage();
    const field = await screen.findByLabelText("Nouvelle tâche");
    fireEvent.change(field, { target: { value: "Préparer le sol" } });
    fireEvent.click(screen.getByRole("button", { name: "Ajouter la tâche" }));
    await waitFor(() => expect(calls.find((a) => a.method === "POST" && a.url === "/api/v1/todolists/600/todos")?.body).toEqual({ title: "Préparer le sol" }));
  });

  it("renomme le modèle", async () => {
    const calls = stub();
    renderPage();
    const name = await screen.findByLabelText("Nom du modèle");
    fireEvent.change(name, { target: { value: "Plantation d'automne" } });
    fireEvent.click(screen.getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.find((a) => a.method === "PATCH" && a.url === "/api/v1/hub_settings/templates/20")?.body).toEqual({ name: "Plantation d'automne" }));
  });

  // Une écriture lente : un second envoi (Entrée tenue, double clic) ne repart pas.
  it("un second envoi pendant l'écriture est ignoré : une liste, une tâche, un renommage, une seule requête chacun", async () => {
    const calls = stub();
    const normal = (globalThis.fetch as unknown as Mock<typeof fetch>).getMockImplementation()!;
    vi.stubGlobal(
      "fetch",
      vi.fn().mockImplementation((url: string, init?: RequestInit) => {
        const method = init?.method ?? "GET";
        if (method === "GET") return normal(url, init);
        calls.push({ url, method: method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
        return new Promise<Response>(() => {});
      }),
    );
    renderPage();
    const writings = () => calls.filter((a) => a.method !== "GET");

    const list = await screen.findByLabelText("Nom de la nouvelle liste");
    fireEvent.change(list, { target: { value: "Après" } });
    fireEvent.submit(list.closest("form")!);
    await waitFor(() => expect(screen.getByRole("button", { name: "Nouvelle liste" })).toHaveAttribute("aria-disabled", "true"));
    fireEvent.submit(list.closest("form")!);
    await waitFor(() => expect(writings().filter((a) => a.url.endsWith("/todosets/500/todolists"))).toHaveLength(1));

    const task = screen.getByLabelText("Nouvelle tâche");
    fireEvent.change(task, { target: { value: "Préparer le sol" } });
    fireEvent.submit(task.closest("form")!);
    await waitFor(() => expect(screen.getByRole("button", { name: "Ajouter la tâche" })).toHaveAttribute("aria-disabled", "true"));
    fireEvent.submit(task.closest("form")!);
    await waitFor(() => expect(writings().filter((a) => a.url.endsWith("/todolists/600/todos"))).toHaveLength(1));

    const name = screen.getByLabelText("Nom du modèle");
    fireEvent.change(name, { target: { value: "Plantation d'automne" } });
    fireEvent.submit(name.closest("form")!);
    await waitFor(() => expect(screen.getByRole("button", { name: "Enregistrer" })).toHaveAttribute("aria-disabled", "true"));
    fireEvent.submit(name.closest("form")!);
    await waitFor(() => expect(writings().filter((a) => a.url.endsWith("/hub_settings/templates/20"))).toHaveLength(1));
    await new Promise((r) => setTimeout(r, 50));
    expect(writings()).toHaveLength(3);
  });
});
