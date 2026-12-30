import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheVente, FormulaireVente, LigneVente, ListeVentes } from "../../api/administratifComptoir";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LIBELLES = { date: "Date", articles: "Articles", buyer: "Acheteur", payment_method: "Paiement", note: "Note", total: "Total TTC" };

const vente = (id: number, articles: string, extra: Partial<LigneVente> = {}): LigneVente => ({
  id, date: "2026-11-20", articles, buyer: { contact: false, nom: "Vente comptoir", url: null }, payment_method: "Espèces", note: null, total: 2500,
  figee: null, note_multiligne: false, valeurs: { sold_at: "2026-11-20", payment_method: "cash", note: "" },
  ...extra,
});

const CLOTURE = "L'exercice 2025 de Semisto ASBL est clôturé.";

const LISTE = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" }, groupes: [], reglages: [] },
  colonnes: { table: "sales", ordre: Object.keys(LIBELLES), masquees: ["note"], requises: ["articles"], defaut: true, libelles: LIBELLES },
  lignes: [vente(1, "2 × Pommier Reinette"), vente(2, "1 × Terreau 40 L", { figee: CLOTURE, date: "2025-12-20" })],
  total: 2, plafond: 5000, tronque: false, totaux: { total: 5000 }, aucune: false,
  options: { paiements: [{ cle: "cash", libelle: "Espèces" }, { cle: "bank_card", libelle: "Carte bancaire" }] },
} as unknown as ListeVentes;

const FICHE: FicheVente = {
  id: 1, date: "2026-11-20", articles: "2 × Pommier Reinette", paiement: { cle: "cash", libelle: "Espèces" }, acheteur: { contact: false, nom: "Vente comptoir", url: null },
  note: null, total_cents: 3750,
  lignes: [
    { id: 11, produit: "Pommier Reinette", prix_cents: 1250, quantite: 2, taux: "6 %", total_cents: 2500 },
    { id: 12, produit: "Livraison", prix_cents: 1250, quantite: 1, taux: "21 %", total_cents: 1250 },
  ],
  ventilation: [
    { taux: "6 %", ht_cents: 2358, tva_cents: 142, ttc_cents: 2500 },
    { taux: "21 %", ht_cents: 1033, tva_cents: 217, ttc_cents: 1250 },
  ],
  recettes: [{ id: 71, numero: "R-2026-0042", taux: "6 %", total_cents: 2500, rapprochee: false }],
  exercice_cloture: null, rapprochee: false,
  suppression: { possible: true, motif_requis: false, refus: null },
  formulaire: {
    sold_at: "2026-11-20", payment_method: "cash", contact_id: null, contact: null, customer_label: "", note: "",
    lignes: [
      { id: 11, shop_product_id: "5", product_name: "Pommier Reinette", unit_price_euros: "12,50", quantity: "2", vat_rate: "6" },
      { id: 12, shop_product_id: null, product_name: "Livraison", unit_price_euros: "12,50", quantity: "1", vat_rate: "21" },
    ],
  },
};

const FORMULAIRE: FormulaireVente = {
  produits: [
    { id: 5, nom: "Pommier Reinette", prix_cents: 1250, prix: "12,50", taux: "6", taux_libelle: "6 %", stock: 8 },
    { id: 6, nom: "Terreau 40 L", prix_cents: 899, prix: "8,99", taux: "21", taux_libelle: "21 %", stock: 3 },
  ],
  taux: [{ cle: "6", libelle: "6 %" }, { cle: "21", libelle: "21 %" }],
  taux_defaut: "21",
  paiements: [{ cle: "cash", libelle: "Espèces" }, { cle: "bank_card", libelle: "Carte bancaire" }],
  date: "2026-12-03",
};

type Appel = { url: string; method: string; body?: string };
type Ecriture = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({ grants = ["administratio"], fiche = FICHE, ecrire }: { grants?: string[]; fiche?: FicheVente; ecrire?: Ecriture } = {}) {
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
      if (url.includes("/my/administration/sales/form")) return ok({ formulaire: FORMULAIRE });
      if (/\/my\/administration\/sales\/\d+$/.test(url)) return ok({ vente: fiche });
      if (url.includes("/my/administration/sales")) return ok({ administratif_ventes: LISTE });
      if (url.includes("/my/administration/contacts")) return ok({ contacts: [{ cle: "9", libelle: "Camille Exemple" }] });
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

describe("Administratif, Ventes", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la liste de l'exercice : l'exercice part à l'API, le total en pied ; une vente d'un exercice clôturé le dit et ne s'ouvre pas en cellule", async () => {
    const appels = stub();
    renderPage("/administration/sales?fiscal_year=2026");
    const tableau = await screen.findByTestId("tableau");
    expect(appels.some((a) => a.url.includes("/my/administration/sales?fiscal_year=2026"))).toBe(true);
    const [libre, figee] = within(tableau).getAllByTestId("rangee");
    expect(within(libre!).getByRole("button", { name: /modifier paiement/i })).toBeInTheDocument();
    expect(within(figee!).queryByRole("button", { name: /modifier/i })).toBeNull();
    expect(within(figee!).getByText("Exercice clôturé")).toBeInTheDocument();
    const pied = within(tableau).getAllByRole("rowgroup").at(-1)!;
    expect(pied).toHaveTextContent("Total · 2 ventes");
    expect(pied).toHaveTextContent("50,00 €");
  });

  it("la fiche : les articles, la TVA par taux, les recettes liées ; Supprimer dit ce qui suit", async () => {
    stub();
    renderPage("/administration/sales?record=1");
    const fiche = await screen.findByTestId("fiche-vente");
    await waitFor(() => expect(document.activeElement).toBe(within(fiche).getByRole("heading", { name: "Vente du 20/11/2026" })));
    const tva = within(fiche).getByRole("table");
    expect(within(tva).getByRole("row", { name: /21 %.*10,33.*2,17.*12,50/ })).toBeInTheDocument();
    expect(within(fiche).getByRole("link", { name: "R-2026-0042" }).getAttribute("href")).toBe("/administration/revenues?record=71");
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer la vente" }));
    expect(within(fiche).getByText(/le stock est rendu/)).toBeInTheDocument();
  });

  it("une vente d'un exercice clôturé : pas de Modifier, la suppression refusée en clair", async () => {
    stub({ fiche: { ...FICHE, exercice_cloture: CLOTURE, suppression: { possible: false, motif_requis: false, refus: "exercice_cloture" } } });
    renderPage("/administration/sales?record=1&mode=edit");
    const fiche = await screen.findByTestId("fiche-vente");
    expect(within(fiche).getByTestId("exercice-cloture")).toHaveTextContent(CLOTURE);
    expect(within(fiche).queryByRole("button", { name: "Modifier" })).toBeNull();
    expect(within(fiche).getByText("Cette vente est dans un exercice clôturé : elle ne se supprime plus.")).toBeInTheDocument();
    expect(screen.queryByTestId("correction-vente")).toBeNull();
  });

  it("Nouvelle vente : les quantités en texte, le total suit ; une quantité illisible est marquée ; puis la fiche", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      ecrire: (url, init) => {
        if (!/\/my\/administration\/sales$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ vente: FICHE }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/sales");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouvelle vente" }));
    const saisie = await screen.findByTestId("saisie-vente");
    const pommier = within(saisie).getByRole("textbox", { name: "Quantité de « Pommier Reinette »" });
    await waitFor(() => expect(document.activeElement).toBe(pommier));
    expect(within(saisie).queryByRole("spinbutton")).toBeNull();
    expect(pommier).toHaveAttribute("inputmode", "numeric");
    // Rien de choisi : refusé à l'écran, sans requête.
    fireEvent.click(within(saisie).getByRole("button", { name: "Valider la vente" }));
    expect(await within(saisie).findByRole("alert")).toHaveTextContent("Sélectionne au moins un produit");
    expect(envois).toHaveLength(0);
    fireEvent.change(pommier, { target: { value: "1,5" } });
    expect(pommier).toHaveAttribute("aria-invalid", "true");
    expect(within(saisie).getByTestId("total-saisie")).toHaveTextContent("illisible");
    fireEvent.change(pommier, { target: { value: "2" } });
    fireEvent.change(within(saisie).getByRole("textbox", { name: "Quantité de « Terreau 40 L »" }), { target: { value: "1" } });
    expect(within(saisie).getByTestId("total-saisie")).toHaveTextContent("33,99 €");
    fireEvent.change(within(saisie).getByRole("combobox", { name: "Moyen de paiement" }), { target: { value: "bank_card" } });
    fireEvent.change(within(saisie).getByRole("textbox", { name: "Nom du client (optionnel)" }), { target: { value: "Camille" } });
    // La note de la v1 (sales/new) : saisie avec la vente.
    fireEvent.change(within(saisie).getByRole("textbox", { name: "Note" }), { target: { value: "Retrait au marché de samedi" } });
    fireEvent.click(within(saisie).getByRole("button", { name: "Valider la vente" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]).toEqual({
      sold_at: "2026-12-03", payment_method: "bank_card", note: "Retrait au marché de samedi", acheteur: "comptoir", contact_id: "", customer_label: "Camille",
      items_attributes: [{ shop_product_id: "5", quantity: "2" }, { shop_product_id: "6", quantity: "1" }],
    });
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
    expect(await screen.findByTestId("fiche-vente")).toBeInTheDocument();
    expect(screen.getByTestId("annonce")).toHaveTextContent("Vente enregistrée : 2 × Pommier Reinette, 37,50 €.");
  });

  it("Modifier : un produit ajouté par la recherche prend le focus sur sa quantité, une ligne retirée part en _destroy", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/\/my\/administration\/sales\/1$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ vente: FICHE })));
      },
    });
    renderPage("/administration/sales?record=1");
    const fiche = await screen.findByTestId("fiche-vente");
    fireEvent.click(within(fiche).getByRole("button", { name: "Modifier" }));
    const form = await screen.findByTestId("correction-vente");
    expect(within(form).getByTestId("total-saisie")).toHaveTextContent("37,50 €");
    fireEvent.click(within(form).getByRole("button", { name: /^Retirer\s?l'article « Livraison »$/ }));
    const ajout = within(form).getByRole("combobox", { name: "Ajouter un produit" });
    fireEvent.focus(ajout);
    fireEvent.change(ajout, { target: { value: "terreau" } });
    fireEvent.click(await within(form).findByRole("option", { name: /Terreau 40 L/ }));
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("textbox", { name: "Quantité, ligne 2" })));
    expect(within(form).getByRole("textbox", { name: "Libellé de l'article, ligne 2" })).toHaveValue("Terreau 40 L");
    expect(within(form).getByTestId("total-saisie")).toHaveTextContent("33,99 €");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]).toMatchObject({
      acheteur: "comptoir",
      items_attributes: [
        { id: 11, shop_product_id: "5", product_name: "Pommier Reinette", unit_price_euros: "12,50", quantity: "2", vat_rate: "6" },
        { id: 12, _destroy: true },
        { shop_product_id: "6", product_name: "Terreau 40 L", unit_price_euros: "8,99", quantity: "1", vat_rate: "21" },
      ],
    });
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Vente enregistrée."));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { name: "Vente du 20/11/2026" })));
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/sales");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });
});
