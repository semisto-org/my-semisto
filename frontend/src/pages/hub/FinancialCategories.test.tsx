import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FinancialCategorySettings } from "../../api/hubSettingsScreens";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

// Les « Catégories comptables » des Réglages du hub : ce qu'offrait la page v1
// `/hub_settings/finance_categories` à l'admin du hub (sans la lentille
// Administratif). Hub et personnes fictifs.

const me = (role: string) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role, default: true }],
    grants: [],
  },
});

const FRAME = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "hub",
      libelle: "Le hub",
      entrees: [
        { cle: "finance_categories", libelle: "Catégories comptables", url: "/app/hub/settings/finance-categories" },
        { cle: "poles", libelle: "Pôles", url: "/app/hub/settings/poles" },
      ],
    },
  ],
};

const STATE = (): FinancialCategorySettings => ({
  ...FRAME,
  categories: [
    { id: 5, libelle: "Loyer", cote: "expense", actif: true },
    { id: 6, libelle: "Ventes de plants", cote: "revenue", actif: false },
  ],
  sides: ["expense", "revenue", "both"],
});

type Call = { url: string; method: string; body?: unknown };

function stub(state: FinancialCategorySettings, { role = "admin", refus: refusal = {} as Record<string, [unknown, number]> } = {}) {
  const calls: Call[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      calls.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      const r = refusal[`${method} ${url}`];
      if (r) return ok(r[0], r[1]);
      if (method === "PATCH") {
        const id = Number(url.split("/").pop());
        const body = JSON.parse(String(init?.body)) as { label?: string; kind?: string; enabled?: boolean };
        const c = state.categories.find((x) => x.id === id)!;
        if (body.label !== undefined) c.libelle = body.label;
        if (body.kind !== undefined) c.cote = body.kind as typeof c.cote;
        if (body.enabled !== undefined) c.actif = body.enabled;
        return ok({ finance_category: {} });
      }
      if (method === "POST") {
        const body = JSON.parse(String(init?.body)) as { label: string; kind: string };
        state.categories.push({ id: 9, libelle: body.label, cote: body.kind as "both", actif: true });
        return ok({ finance_category: {} }, 201);
      }
      if (url === "/api/v1/my/hub/settings/finance-categories") return ok({ hub_reglages_categories_financieres: state });
      return ok({});
    }),
  );
  return calls;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/hub/settings/finance-categories"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const announcement = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const row = (name: string) => screen.getAllByTestId("finance-category-row").find((n) => n.textContent?.includes(name))!;

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Réglages du hub : Catégories comptables", () => {
  it("un membre non admin voit l'accès réservé", async () => {
    stub(STATE(), { role: "member" });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("liste les catégories avec leur côté et leur état, sans lentille Administratif", async () => {
    stub(STATE());
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Catégories comptables" })).toBeInTheDocument();
    expect(await screen.findByTestId("finance-categories-list")).toBeInTheDocument();
    expect(row("Loyer")).toHaveTextContent("Activée");
    expect(within(row("Loyer")).getByLabelText("Côté")).toHaveValue("expense");
    expect(row("Ventes de plants")).toHaveTextContent("Désactivée");
    expect(within(row("Ventes de plants")).getByLabelText("Côté")).toHaveValue("revenue");
  });

  it("état vide : la première catégorie s'ajoute en dessous", async () => {
    stub({ ...STATE(), categories: [] });
    renderPage();
    expect(await screen.findByTestId("categories-financieres-vide")).toHaveTextContent("Aucune catégorie pour l'instant. Ajoute la première ci-dessous.");
  });

  it("renomme, change de côté, désactive : les trois gestes de la page v1, annoncés", async () => {
    const calls = stub(STATE());
    renderPage();
    await screen.findByTestId("finance-categories-list");

    const field = within(row("Loyer")).getByLabelText("Nom");
    fireEvent.change(field, { target: { value: "Loyers et charges" } });
    fireEvent.click(within(row("Loyer")).getByRole("button", { name: "Renommer la catégorie Loyer" }));
    await waitFor(() => expect(announcement()).toHaveTextContent("Catégorie renommée en « Loyers et charges »."));
    expect(calls.find((a) => a.method === "PATCH" && a.url.endsWith("/5"))?.body).toEqual({ label: "Loyers et charges" });

    fireEvent.change(within(row("Loyers et charges")).getByLabelText("Côté"), { target: { value: "both" } });
    await waitFor(() => expect(announcement()).toHaveTextContent("les deux"));
    expect(calls.filter((a) => a.method === "PATCH").at(-1)?.body).toEqual({ kind: "both" });

    fireEvent.click(within(row("Loyers et charges")).getByRole("button", { name: /^Désactiver la catégorie/ }));
    await waitFor(() => expect(announcement()).toHaveTextContent("désactivée."));
    expect(calls.filter((a) => a.method === "PATCH").at(-1)?.body).toEqual({ enabled: false });
  });

  it("un nom vide ou refusé se dit sur le champ, qui prend le focus", async () => {
    stub(STATE(), { refus: { "PATCH /api/v1/hub_settings/finance_categories/6": [{ error: { code: "invalid", messages: ["Le libellé est déjà pris."] } }, 422] } });
    renderPage();
    await screen.findByTestId("finance-categories-list");

    const field = within(row("Ventes de plants")).getByLabelText("Nom");
    fireEvent.change(field, { target: { value: "  " } });
    fireEvent.click(within(row("Ventes de plants")).getByRole("button", { name: /^Renommer/ }));
    await waitFor(() => expect(field).toHaveFocus());
    expect(field).toHaveAttribute("aria-invalid", "true");
    expect(field).toHaveAccessibleDescription("Nom de la catégorie : à remplir.");

    fireEvent.change(field, { target: { value: "Loyer" } });
    fireEvent.click(within(row("Ventes de plants")).getByRole("button", { name: /^Renommer/ }));
    await waitFor(() => expect(field).toHaveAccessibleDescription("Pas renommée : Le libellé est déjà pris."));
    expect(field).toHaveFocus();
  });

  it("ajoute une catégorie du côté choisi, le focus revient au champ", async () => {
    const calls = stub(STATE());
    renderPage();
    await screen.findByTestId("finance-categories-list");

    const field = screen.getByLabelText("Nouvelle catégorie");
    fireEvent.change(field, { target: { value: "Matériel" } });
    fireEvent.change(screen.getAllByLabelText("Côté").at(-1)!, { target: { value: "expense" } });
    fireEvent.click(screen.getByTestId("add-finance-category"));
    await waitFor(() => expect(announcement()).toHaveTextContent("Catégorie « Matériel » ajoutée."));
    expect(calls.find((a) => a.method === "POST")?.body).toEqual({ label: "Matériel", kind: "expense" });
    expect(field).toHaveFocus();
    expect(field).toHaveValue("");
    expect(await screen.findByText("Matériel", { selector: "span" })).toBeInTheDocument();
  });
});
