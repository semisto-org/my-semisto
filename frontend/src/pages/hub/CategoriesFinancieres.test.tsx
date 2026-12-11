import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ReglagesCategoriesFinancieres } from "../../api/hubReglages";
import { repondreSommaireVide } from "../../test/sommaireVide";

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

const CADRE = {
  hub: { id: 1, nom: "Semisto Wallonie" },
  navigation: [
    {
      cle: "hub",
      libelle: "Le hub",
      entrees: [
        { cle: "finance_categories", libelle: "Catégories comptables", url: "/app/hub/reglages/categories-financieres" },
        { cle: "poles", libelle: "Pôles", url: "/app/hub/reglages/poles" },
      ],
    },
  ],
};

const ETAT = (): ReglagesCategoriesFinancieres => ({
  ...CADRE,
  categories: [
    { id: 5, libelle: "Loyer", cote: "expense", actif: true },
    { id: 6, libelle: "Ventes de plants", cote: "revenue", actif: false },
  ],
  cotes: ["expense", "revenue", "both"],
});

type Appel = { url: string; method: string; body?: unknown };

function stub(etat: ReglagesCategoriesFinancieres, { role = "admin", refus = {} as Record<string, [unknown, number]> } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      const method = init?.method ?? "GET";
      appels.push({ url, method, body: init?.body ? JSON.parse(String(init.body)) : undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(role));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      const r = refus[`${method} ${url}`];
      if (r) return ok(r[0], r[1]);
      if (method === "PATCH") {
        const id = Number(url.split("/").pop());
        const corps = JSON.parse(String(init?.body)) as { label?: string; kind?: string; enabled?: boolean };
        const c = etat.categories.find((x) => x.id === id)!;
        if (corps.label !== undefined) c.libelle = corps.label;
        if (corps.kind !== undefined) c.cote = corps.kind as typeof c.cote;
        if (corps.enabled !== undefined) c.actif = corps.enabled;
        return ok({ finance_category: {} });
      }
      if (method === "POST") {
        const corps = JSON.parse(String(init?.body)) as { label: string; kind: string };
        etat.categories.push({ id: 9, libelle: corps.label, cote: corps.kind as "both", actif: true });
        return ok({ finance_category: {} }, 201);
      }
      if (url === "/api/v1/my/hub/reglages/categories-financieres") return ok({ hub_reglages_categories_financieres: etat });
      return ok({});
    }),
  );
  return appels;
}

function renderPage() {
  const router = createMemoryRouter(routes, { initialEntries: ["/hub/reglages/categories-financieres"] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
}

const annonce = () => screen.getAllByRole("status").find((n) => n.className.includes("empty:sr-only"))!;
const ligne = (nom: string) => screen.getAllByTestId("finance-category-row").find((n) => n.textContent?.includes(nom))!;

afterEach(() => {
  cleanup();
  vi.unstubAllGlobals();
});

describe("Réglages du hub : Catégories comptables", () => {
  it("un membre non admin voit l'accès réservé", async () => {
    stub(ETAT(), { role: "member" });
    renderPage();
    expect(await screen.findByRole("heading", { name: "Accès réservé" })).toBeInTheDocument();
  });

  it("liste les catégories avec leur côté et leur état, sans lentille Administratif", async () => {
    stub(ETAT());
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Catégories comptables" })).toBeInTheDocument();
    expect(await screen.findByTestId("finance-categories-list")).toBeInTheDocument();
    expect(ligne("Loyer")).toHaveTextContent("Activée");
    expect(within(ligne("Loyer")).getByLabelText("Côté")).toHaveValue("expense");
    expect(ligne("Ventes de plants")).toHaveTextContent("Désactivée");
    expect(within(ligne("Ventes de plants")).getByLabelText("Côté")).toHaveValue("revenue");
  });

  it("état vide : la première catégorie s'ajoute en dessous", async () => {
    stub({ ...ETAT(), categories: [] });
    renderPage();
    expect(await screen.findByTestId("categories-financieres-vide")).toHaveTextContent("Aucune catégorie pour l'instant. Ajoute la première ci-dessous.");
  });

  it("renomme, change de côté, désactive : les trois gestes de la page v1, annoncés", async () => {
    const appels = stub(ETAT());
    renderPage();
    await screen.findByTestId("finance-categories-list");

    const champ = within(ligne("Loyer")).getByLabelText("Nom");
    fireEvent.change(champ, { target: { value: "Loyers et charges" } });
    fireEvent.click(within(ligne("Loyer")).getByRole("button", { name: "Renommer la catégorie Loyer" }));
    await waitFor(() => expect(annonce()).toHaveTextContent("Catégorie renommée en « Loyers et charges »."));
    expect(appels.find((a) => a.method === "PATCH" && a.url.endsWith("/5"))?.body).toEqual({ label: "Loyers et charges" });

    fireEvent.change(within(ligne("Loyers et charges")).getByLabelText("Côté"), { target: { value: "both" } });
    await waitFor(() => expect(annonce()).toHaveTextContent("les deux"));
    expect(appels.filter((a) => a.method === "PATCH").at(-1)?.body).toEqual({ kind: "both" });

    fireEvent.click(within(ligne("Loyers et charges")).getByRole("button", { name: /^Désactiver la catégorie/ }));
    await waitFor(() => expect(annonce()).toHaveTextContent("désactivée."));
    expect(appels.filter((a) => a.method === "PATCH").at(-1)?.body).toEqual({ enabled: false });
  });

  it("un nom vide ou refusé se dit sur le champ, qui prend le focus", async () => {
    stub(ETAT(), { refus: { "PATCH /api/v1/hub_settings/finance_categories/6": [{ error: { code: "invalid", messages: ["Le libellé est déjà pris."] } }, 422] } });
    renderPage();
    await screen.findByTestId("finance-categories-list");

    const champ = within(ligne("Ventes de plants")).getByLabelText("Nom");
    fireEvent.change(champ, { target: { value: "  " } });
    fireEvent.click(within(ligne("Ventes de plants")).getByRole("button", { name: /^Renommer/ }));
    await waitFor(() => expect(champ).toHaveFocus());
    expect(champ).toHaveAttribute("aria-invalid", "true");
    expect(champ).toHaveAccessibleDescription("Nom de la catégorie : à remplir.");

    fireEvent.change(champ, { target: { value: "Loyer" } });
    fireEvent.click(within(ligne("Ventes de plants")).getByRole("button", { name: /^Renommer/ }));
    await waitFor(() => expect(champ).toHaveAccessibleDescription("Pas renommée : Le libellé est déjà pris."));
    expect(champ).toHaveFocus();
  });

  it("ajoute une catégorie du côté choisi, le focus revient au champ", async () => {
    const appels = stub(ETAT());
    renderPage();
    await screen.findByTestId("finance-categories-list");

    const champ = screen.getByLabelText("Nouvelle catégorie");
    fireEvent.change(champ, { target: { value: "Matériel" } });
    fireEvent.change(screen.getAllByLabelText("Côté").at(-1)!, { target: { value: "expense" } });
    fireEvent.click(screen.getByTestId("add-finance-category"));
    await waitFor(() => expect(annonce()).toHaveTextContent("Catégorie « Matériel » ajoutée."));
    expect(appels.find((a) => a.method === "POST")?.body).toEqual({ label: "Matériel", kind: "expense" });
    expect(champ).toHaveFocus();
    expect(champ).toHaveValue("");
    expect(await screen.findByText("Matériel", { selector: "span" })).toBeInTheDocument();
  });
});
