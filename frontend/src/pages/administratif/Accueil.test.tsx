import { QueryClientProvider } from "@tanstack/react-query";
import { act, cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { AccueilAdministratif } from "../../api/administratif";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const ECRANS: Record<string, string> = { transactions: "transactions", reconciliation: "reconciliation", expenses: "expenses", revenues: "revenues", structures: "structures", finance_categories: "categories", caisse: "cash" };
const v1 = (chemin: string) => `/app/administration/${ECRANS[chemin]}?fiscal_year=2026`;
const entree = (cle: string, libelle: string, url: string, badge: number | null = null) => ({ cle, libelle, url, badge });

const ACCUEIL: AccueilAdministratif = {
  contexte: {
    structures: [{ id: 1, nom: "Semisto ASBL" }, { id: 2, nom: "Yggdrasil" }],
    structure: null,
    exercice: 2026,
    exercices: [{ annee: 2026, cloture: false }, { annee: 2025, cloture: true }],
    admin: false,
  },
  barre: {
    accueil: entree("overview", "Accueil", "/app/administration"),
    groupes: [
      { cle: "argent", libelle: "Argent", entrees: [entree("transactions", "Mouvements", v1("transactions")), entree("reconciliation", "Rapprochement", v1("reconciliation"), 4)] },
      { cle: "pieces", libelle: "Pièces", entrees: [entree("expenses", "Dépenses", v1("expenses"), 2)] },
    ],
    reglages: [entree("structures", "Réglages", v1("structures")), entree("finance_categories", "Catégories", v1("finance_categories"))],
  },
  periode: { libelle: "Exercice 2026", annee: 2026, trimestre: { cle: "2026-T4", libelle: "Ce trimestre" }, actif: "exercice" },
  indicateurs: {
    annee_comparee: 2025,
    recettes: { cents: 1_250_000, ecart: 12, serie: [0, 100, 200] },
    depenses: { cents: 1_400_000, ecart: 8, serie: [100, 0, 300] },
    resultat: { cents: -150_000, pot_commun_cents: 20_000, serie: [-100, 100, -100] },
    caisse: { cents: 8_000, au: null, serie: [], url: v1("caisse") },
  },
  vide: false,
  en_suspens: {
    a_payer: {
      titre: "Paiements à faire", vide: "Rien à payer, tout est réglé.", total_cents: 16_000, nombre: 3, en_traitement: 1, en_retard: 1, en_retard_cents: 3_000,
      url: "/app/administration/expenses?fiscal_year=2026&status=ready_for_payment", autres: 1,
      pieces: [
        { id: 7, libelle: "Pépinière Exemple", detail: "Plants de haie", en_traitement: false, echeance: "2026-10-23", jours_de_retard: 10, montant_cents: 3_000, url: "/app/administration/expenses?record=7" },
        { id: 8, libelle: "Facture récente", detail: null, en_traitement: true, echeance: "2026-12-30", jours_de_retard: null, montant_cents: 12_000, url: "/app/administration/expenses?record=8" },
      ],
    },
    a_encaisser: {
      titre: "Recettes en attente de paiement", vide: "Aucune recette en attente.", total_cents: 0, nombre: 0, en_traitement: 0, en_retard: 0, en_retard_cents: 0,
      url: "/app/administration/revenues?fiscal_year=2026&status=confirmed", autres: 0, pieces: [],
    },
  },
  a_traiter: {
    total: 3,
    lignes: [{ cle: "depenses_sans_justificatif", libelle: "Dépenses sans justificatif", indice: null, ton: "a_faire", nombre: 3, montant_cents: 4_000, url: "/app/administration/expenses?receipt=manquant" }],
  },
  echeances: [{ cle: "tva", date: "2027-01-20", titre: "Déclaration TVA T4 2026", detail: "Semisto ASBL", jours: 5, url: "/app/administration/vat?fiscal_year=2026" }],
  recentes: {
    recettes: { url: v1("revenues"), pieces: [{ id: 3, libelle: "Atelier greffe", date: "2026-11-28", detail: "Formations", montant_cents: 50_000, url: "/app/administration/revenues?record=3" }] },
    depenses: { url: v1("expenses"), pieces: [] },
  },
};

function stub({ grants = ["administratio"], accueil = ACCUEIL, statut = 200 }: { grants?: string[]; accueil?: AccueilAdministratif; statut?: number } = {}) {
  const appels: string[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string) => {
      appels.push(url);
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/home"))
        return statut === 200 ? ok({ administratif_accueil: accueil }) : ok({ error: { code: "insufficient_scope" } }, statut);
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

describe("Administratif, accueil", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la barre : l'accueil courant, les groupes, les écrans v1 avec leurs badges, et l'entrée de navigation", async () => {
    stub();
    renderPage("/administration");
    await screen.findByTestId("indicateurs");
    expect(screen.getByRole("heading", { level: 1, name: "Administratif" })).toBeInTheDocument();
    expect(screen.getByText("Toutes les structures · Exercice 2026")).toBeInTheDocument();

    const nav = screen.getByRole("navigation", { name: "Sections d'Administratif" });
    expect(within(nav).getByRole("link", { name: "Accueil" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "Accueil" })).toHaveAttribute("href", "/administration");
    expect(within(nav).getByRole("link", { name: "Mouvements" })).toHaveAttribute("href", "/administration/transactions?fiscal_year=2026");
    // Le badge se lit, pas seulement en couleur.
    const depenses = within(nav).getByRole("link", { name: /^Dépenses/ });
    expect(depenses).toHaveTextContent("Dépenses, 2 en attente");
    expect(depenses).toHaveAttribute("href", "/administration/expenses?fiscal_year=2026");
    expect(within(nav).getByRole("list", { name: "Argent" })).toBeInTheDocument();
    expect(within(nav).getByRole("link", { name: "Catégories" })).toBeInTheDocument();

    const principales = screen.getAllByRole("navigation", { name: "Navigation principale" });
    expect(within(principales[0]!).getByRole("link", { name: "Administratif" })).toHaveAttribute("href", "/administration");
  });

  it("les indicateurs : montants, écart à l'an passé dit en texte, résultat négatif, caisse vers la v1", async () => {
    stub();
    renderPage("/administration");
    await screen.findByTestId("indicateurs");
    expect(screen.getByTestId("kpi-recettes").textContent).toMatch(/12\s?500,00\s?€/);
    expect(screen.getByText("+12 % vs 2025 à date")).toHaveClass("text-encre");
    // Des dépenses en hausse : une mauvaise nouvelle.
    expect(screen.getByText("+8 % vs 2025 à date")).toHaveClass("text-ton-erreur");
    expect(screen.getByTestId("kpi-resultat")).toHaveClass("text-ton-erreur");
    expect(screen.getByText(/dont pot commun 200,00/)).toBeInTheDocument();
    expect(screen.getByTestId("kpi-caisse").closest("a")).toHaveAttribute("href", "/administration/cash?fiscal_year=2026");
  });

  it("l'argent en suspens, À traiter, les échéances et les pièces récentes", async () => {
    stub();
    renderPage("/administration");
    const payer = await screen.findByTestId("suspens-a-payer");
    expect(within(payer).getByRole("heading", { name: "Paiements à faire" })).toBeInTheDocument();
    expect(within(payer).getByText(/3 pièces · dont 1 en traitement/)).toBeInTheDocument();
    expect(within(payer).getByText(/1 en retard \(30,00\s?€\)/)).toBeInTheDocument();
    const [retard, traitement] = within(payer).getAllByTestId("piece-en-suspens");
    expect(retard).toHaveAttribute("href", "/administration/expenses?record=7");
    expect(within(retard!).getByText("En retard de 10 jours")).toBeInTheDocument();
    expect(within(traitement!).getByText("En traitement")).toBeInTheDocument();
    expect(within(traitement!).getByText("Échéance 30 déc")).toBeInTheDocument();
    expect(within(payer).getByRole("link", { name: "Et 1 autre pièce" })).toHaveAttribute("href", "/administration/expenses?fiscal_year=2026&status=ready_for_payment");
    expect(within(screen.getByTestId("suspens-a-encaisser")).getByText("Aucune recette en attente.")).toBeInTheDocument();

    const ligne = screen.getByTestId("ligne-depenses_sans_justificatif");
    expect(ligne).toHaveAttribute("href", "/administration/expenses?receipt=manquant");
    expect(within(ligne).getByText("Dépenses sans justificatif")).toBeInTheDocument();
    expect(screen.getByText("3 éléments demandent un geste")).toBeInTheDocument();

    expect(within(screen.getByTestId("echeance-tva")).getByText("Dans 5 j")).toBeInTheDocument();
    expect(within(screen.getByTestId("recentes-recettes")).getByRole("link", { name: /Atelier greffe/ })).toHaveAttribute("href", "/administration/revenues?record=3");
    expect(screen.getByText("Aucune dépense récente.")).toBeInTheDocument();
  });

  it("la structure et l'exercice : des liens qu'on déplie, qui réécrivent l'adresse et relisent les chiffres", async () => {
    const appels = stub();
    const router = renderPage("/administration");
    await screen.findByTestId("indicateurs");
    const bouton = within(screen.getByTestId("structure")).getByRole("button", { name: /Structure/ });
    expect(bouton).toHaveAttribute("aria-expanded", "false");
    fireEvent.click(bouton);
    expect(bouton).toHaveAttribute("aria-expanded", "true");
    expect(within(screen.getByTestId("structure")).getByRole("link", { name: "Toutes les structures" })).toHaveAttribute("aria-current", "true");
    fireEvent.click(within(screen.getByTestId("structure")).getByRole("link", { name: "Yggdrasil" }));
    await waitFor(() => expect(router.state.location.search).toBe("?structure_id=2"));
    await waitFor(() => expect(appels.some((u) => u.includes("/my/administration/home?structure_id=2"))).toBe(true));
    await waitFor(() => expect(document.activeElement).toBe(bouton));
    expect(bouton).toHaveAttribute("aria-expanded", "false");

    const exercice = within(screen.getByTestId("exercice")).getByRole("button", { name: /Exercice/ });
    fireEvent.click(exercice);
    const choix = within(screen.getByTestId("exercice")).getByRole("link", { name: /Exercice 2025/ });
    expect(choix).toHaveTextContent("Clôturé");
    // Échap referme la liste et rend le focus au bouton.
    act(() => choix.focus());
    fireEvent.keyDown(choix, { key: "Escape" });
    expect(exercice).toHaveAttribute("aria-expanded", "false");
    expect(document.activeElement).toBe(exercice);

    // Tab hors de la liste la referme.
    fireEvent.click(exercice);
    const dernier = within(screen.getByTestId("exercice")).getByRole("link", { name: "Tous les exercices" });
    fireEvent.blur(dernier, { relatedTarget: screen.getByRole("heading", { level: 1 }) });
    expect(exercice).toHaveAttribute("aria-expanded", "false");
  });

  it("la période : Ce trimestre ou l'exercice, en liens", async () => {
    const appels = stub();
    const router = renderPage("/administration?fiscal_year=2026");
    await screen.findByTestId("indicateurs");
    const periode = screen.getByRole("navigation", { name: "Période des indicateurs" });
    expect(within(periode).getByRole("link", { name: "Exercice 2026" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(within(periode).getByRole("link", { name: "Ce trimestre" }));
    await waitFor(() => expect(router.state.location.search).toBe("?fiscal_year=2026&period=2026-T4"));
    await waitFor(() => expect(appels.some((u) => u.includes("fiscal_year=2026&period=2026-T4"))).toBe(true));
  });

  it("un hub sans pièce : l'état vide, sans blocs", async () => {
    stub({ accueil: { ...ACCUEIL, vide: true, en_suspens: null, a_traiter: null, echeances: [], recentes: null } });
    renderPage("/administration");
    expect(await screen.findByTestId("accueil-vide")).toHaveTextContent("Les finances du hub, en un coup d'œil");
    expect(screen.queryByTestId("a-traiter")).toBeNull();
  });

  it("sans la lentille : ni requête ni entrée, l'accès réservé", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((u) => u.includes("/my/administration"))).toBe(false);
    expect(screen.queryByRole("link", { name: "Administratif" })).toBeNull();
  });

  it("un 403 du serveur dit aussi l'accès réservé", async () => {
    stub({ statut: 403 });
    renderPage("/administration");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
  });
});
