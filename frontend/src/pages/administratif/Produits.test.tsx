import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { LigneProduit, ListeProduits } from "../../api/administratifComptoir";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LIBELLES = { name: "Nom", sku: "Référence", vat_rate: "TVA", price: "Prix TTC", stock: "Stock", value: "Valeur du stock", stock_kind: "Type de stock", active: "État", description: "Description" };

const produit = (id: number, name: string, extra: Partial<LigneProduit> = {}): LigneProduit => ({
  id, name, sku: null, vat_rate: "6 %", price: 1250, stock: 4, en_stock: true, value: 5000, stock_kind: "En propre", active: true, description: null,
  valeurs: { name, sku: "", price_euros: "12,50", vat_rate: "6", stock_quantity: "4", stock_kind: "owned", active: "true", description: "" },
  ...extra,
});

const LISTE: ListeProduits = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  colonnes: { table: "products", ordre: Object.keys(LIBELLES), masquees: ["value", "stock_kind", "description"], requises: ["name"], defaut: true, libelles: LIBELLES },
  lignes: [produit(1, "Pommier Reinette"), produit(2, "Terreau 40 L", { stock: 0, en_stock: false, value: 0, vat_rate: "21 %" })],
  total: 2,
  totaux: { stock: 4, value: 5000 },
  options: {
    taux: [{ cle: "6", libelle: "6 %" }, { cle: "21", libelle: "21 %" }],
    types_stock: [{ cle: "owned", libelle: "En propre" }, { cle: "consignment", libelle: "Dépôt-vente" }],
    etats: [{ cle: "true", libelle: "Actif" }, { cle: "false", libelle: "Inactif" }],
    taux_defaut: "21",
  },
} as unknown as ListeProduits;

type Appel = { url: string; method: string; body?: string };
type Ecriture = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({ grants = ["administratio"], liste = LISTE, ecrire }: { grants?: string[]; liste?: ListeProduits; ecrire?: Ecriture } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET" && ecrire) {
        const r = ecrire(url, init);
        if (r) return r;
      }
      if (url.includes("/my/administration/products")) return ok({ administratif_produits: liste });
      return ok({});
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

const refus = (champs: Record<string, string[]>, messages: string[]) =>
  Promise.resolve(new Response(JSON.stringify({ error: { code: "invalid", messages, champs } }), { status: 422 }));

describe("Administratif, Produits", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le catalogue : les colonnes choisies, la rupture dite en texte, le stock et sa valeur en pied", async () => {
    stub();
    renderPage("/administration/products");
    const tableau = await screen.findByTestId("tableau");
    const entetes = within(tableau).getAllByRole("columnheader").map((h) => h.textContent).filter((t) => t !== "Ouvrir");
    expect(entetes).toEqual(["Nom", "Référence", "TVA", "Prix TTC", "Stock", "État"]);
    const [, terreau] = within(tableau).getAllByTestId("rangee");
    expect(within(terreau!).getByText("(rupture)")).toBeInTheDocument();
    const pied = within(tableau).getAllByRole("rowgroup").at(-1)!;
    expect(pied).toHaveTextContent("Total · 2 produits");
    expect(pied).toHaveTextContent("4");
  });

  it("une cellule : le prix part en texte tel que tapé, l'enregistrement est annoncé", async () => {
    const champs: unknown[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/my/administration/products/1/field")) return undefined;
        champs.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ ligne: produit(1, "Pommier Reinette", { price: 123450 }) })));
      },
    });
    renderPage("/administration/products");
    await screen.findByTestId("tableau");
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier prix ttc/i }));
    const panneau = screen.getByTestId("panneau-cellule");
    const champ = within(panneau).getByRole("textbox", { name: "Prix TTC" });
    expect(champ).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(champ, { target: { value: "1.234,50" } });
    fireEvent.submit(panneau);
    await waitFor(() => expect(champs).toEqual([{ field: "price_euros", value: "1.234,50" }]));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (prix ttc) pour « Pommier Reinette »."));
  });

  it("Nouveau produit : le taux du hub d'office, le prix en texte ; un prix illisible est refusé en clair, le champ marqué", async () => {
    const envois: Record<string, unknown>[] = [];
    let premier = true;
    stub({
      ecrire: (url, init) => {
        if (!/\/my\/administration\/products$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        if (premier) {
          premier = false;
          return refus({ price_euros: ["n'est pas un montant lisible"] }, ["Prix TTC n'est pas un montant lisible"]);
        }
        return Promise.resolve(new Response(JSON.stringify({ produit: produit(3, "Sureau") }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/products");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouveau produit" }));
    const formulaire = await screen.findByTestId("formulaire-produit");
    const nom = within(formulaire).getByRole("textbox", { name: "Nom" });
    await waitFor(() => expect(document.activeElement).toBe(nom));
    expect(within(formulaire).getByRole("combobox", { name: "TVA" })).toHaveValue("21");
    expect(within(formulaire).queryByRole("spinbutton")).toBeNull();
    fireEvent.change(nom, { target: { value: "Sureau" } });
    const prix = within(formulaire).getByRole("textbox", { name: "Prix TTC, en euros" });
    expect(prix).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(prix, { target: { value: "douze" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer le produit" }));
    const alerte = await within(formulaire).findByRole("alert");
    expect(alerte).toHaveTextContent("Prix TTC n'est pas un montant lisible");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
    expect(prix).toHaveAttribute("aria-invalid", "true");
    fireEvent.change(prix, { target: { value: "12,50" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer le produit" }));
    await waitFor(() => expect(envois).toHaveLength(2));
    expect(envois[1]).toMatchObject({ name: "Sureau", price_euros: "12,50", vat_rate: "21", stock_kind: "owned", active: "true" });
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Produit « Sureau » créé.");
  });

  it("Supprimer un produit : sans motif, le focus va à la rangée voisine", async () => {
    const suppressions: string[] = [];
    stub({
      ecrire: (url, init) => {
        if (init.method !== "DELETE" || !/products\/1$/.test(url)) return undefined;
        suppressions.push(url);
        return Promise.resolve(new Response(null, { status: 204 }));
      },
    });
    renderPage("/administration/products?record=1");
    const formulaire = await screen.findByTestId("formulaire-produit");
    expect(within(formulaire).getByRole("textbox", { name: "Nom" })).toHaveValue("Pommier Reinette");
    fireEvent.click(screen.getByRole("button", { name: "Supprimer le produit" }));
    expect(screen.getByText("Le produit quitte le catalogue. Les ventes passées gardent son nom, son prix et son taux.")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(suppressions).toHaveLength(1));
    await waitFor(() => expect(screen.queryByTestId("formulaire-produit")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Terreau 40 L »" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Produit « Pommier Reinette » supprimé.");
  });

  it("aucun produit : la liste vide le dit", async () => {
    stub({ liste: { ...LISTE, lignes: [], total: 0, totaux: { stock: 0, value: 0 } } });
    renderPage("/administration/products");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucun produit");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/products");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });
});
