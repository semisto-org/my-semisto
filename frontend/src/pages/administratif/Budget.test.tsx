import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import { requeteBudget, type Budget, type EcranBudget, type RangeeBudget, type VueBudget } from "../../api/administratifBudget";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "admin", default: true }],
    grants,
  },
});

const CADRE = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: { id: 1, nom: "Semisto ASBL" }, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: true },
  barre: { accueil: { cle: "overview", libelle: "Accueil", url: "/app/administratif" }, groupes: [], reglages: [] },
};

const rangee = (r: Partial<RangeeBudget>): RangeeBudget => ({
  cle: "ligne-1", ligne_id: 1, sens: "revenue", pole: { cle: "3", libelle: "Academy" }, pole_libelle: "Academy", categorie: "Formations",
  categorie_libelle: "Formations", hors_budget: false, budget_cents: 800000, realise_cents: 200000, ecart_cents: -600000, defavorable: true,
  pourcent: 25, budgeter_cents: null, confirmation_retrait: "Retirer la ligne « Formations » (8 000,00 €) ? Son réalisé passera hors budget.", ...r,
});

const FORMATIONS = rangee({});
const HORS = rangee({ cle: "hors-expense-0", ligne_id: null, sens: "expense", categorie: "Réparations", categorie_libelle: "Réparations", hors_budget: true,
  budget_cents: 0, realise_cents: 30000, ecart_cents: 30000, pourcent: null, budgeter_cents: 30000, confirmation_retrait: null });
const REPARATIONS = rangee({ cle: "ligne-2", ligne_id: 2, sens: "expense", categorie: "Réparations", categorie_libelle: "Réparations", budget_cents: 30000,
  realise_cents: 30000, ecart_cents: 0, defavorable: false, pourcent: 100 });

const BUDGET: Budget = {
  id: 4,
  statut: { cle: "draft", libelle: "Brouillon" },
  bandeau: { titre: "Brouillon : ajuste les montants, puis fais-le approuver par l'assemblée générale. Approuvé, il se fige.", effet: null },
  ecoule_pourcent: 92,
  ecoule: "92 % de l'année écoulée : le trait sur chaque barre marque où on « devrait » en être.",
  indicateurs: [
    { cle: "revenues", libelle: "Recettes", realise_cents: 200000, budget_cents: 800000 },
    { cle: "expenses", libelle: "Dépenses", realise_cents: 30000, budget_cents: 0 },
    { cle: "result", libelle: "Résultat", realise_cents: 170000, budget_cents: 800000 },
  ],
  sections: [
    { cle: "revenue", libelle: "Recettes", lignes: [FORMATIONS], total: { budget_cents: 800000, realise_cents: 200000, ecart_cents: -600000 } },
    { cle: "expense", libelle: "Dépenses", lignes: [HORS], total: { budget_cents: 0, realise_cents: 30000, ecart_cents: 30000 } },
  ],
  notes: "",
  aide_rapprochement: "Le réalisé se range sur la ligne du même pôle et de la même catégorie.",
  gestes: { lignes: true, notes: true, preremplir: true, approuver: true, retirer: false },
  confirmations: { preremplir: "Toutes les lignes du budget seront remplacées par le réalisé 2025. Continuer ?", retirer: "Le budget redeviendra un brouillon modifiable. Continuer ?" },
  preremplir: "Remplacer les lignes par le réalisé 2025",
  approbation: { aide: "L'assemblée générale vote le budget de l'année.", assemblee: null, assemblees: [{ cle: "5", libelle: "AG ordinaire" }],
    nouvelle_assemblee: "/administratio/general-assemblies/new", admins_seulement: null },
  poles: [{ cle: "3", libelle: "Academy" }],
  categories: { revenue: ["Formations"], expense: ["Réparations"] },
};

const VUE: VueBudget = { structure: { id: 1, nom: "Semisto ASBL" }, annee: 2026, annees: [2027, 2026], admin: true, budget: BUDGET, vide: null };
const VIDE: VueBudget = { ...VUE, budget: null,
  vide: { titre: "Pas encore de budget pour 2026.", aide: "Le plus simple : partir du réalisé 2025.", preremplir: "Pré-remplir avec le réalisé 2025", page_blanche: "Partir d'une page blanche" } };
const APPROUVE: VueBudget = { ...VUE, budget: { ...BUDGET, statut: { cle: "approved", libelle: "Approuvé" },
  bandeau: { titre: "Approuvé par l'assemblée générale : AG ordinaire.", effet: "Ce budget est figé." },
  gestes: { lignes: false, notes: false, preremplir: false, approuver: false, retirer: true } } };

type Appel = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], vue = VUE, geste }: { grants?: string[]; vue?: VueBudget; geste?: (url: string, method: string, body: string) => Promise<Response> } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET") return geste ? geste(url, init.method, init.body as string) : ok({});
      if (url.includes("/my/administratif/budget")) return ok({ administratif_budget: { ...CADRE, ...vue } satisfies EcranBudget });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(entree = "/administratif/budget?structure_id=1") {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const reponse = (budget: VueBudget, message: string, ligne_id: number | null = null) =>
  Promise.resolve(new Response(JSON.stringify({ budget, message, ligne_id }), { status: 200 }));
const refus = (code: string, message: string) => Promise.resolve(new Response(JSON.stringify({ error: { code, messages: [message] } }), { status: 422 }));

describe("Administratif, budget", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("la requête garde la structure, l'exercice et l'année", () => {
    expect(requeteBudget(new URLSearchParams("structure_id=2&exercice=2025&annee=2027&x=1"))).toBe("/my/administratif/budget?structure_id=2&exercice=2025&annee=2027");
    // Le lien de l'échéancier porte `year` (le nom v1) : il devient l'année du budget.
    expect(requeteBudget(new URLSearchParams("structure_id=2&exercice=2026&year=2027"))).toBe("/my/administratif/budget?structure_id=2&exercice=2026&annee=2027");
  });

  it("le budget contre le réalisé : indicateurs, lignes, hors budget", async () => {
    stub();
    renderPage();
    expect(await screen.findByRole("heading", { level: 1, name: "Budget 2026" })).toBeInTheDocument();
    expect(screen.getByTestId("indicateurs")).toHaveTextContent("Recettes");
    const recettes = screen.getByTestId("tableau-revenue");
    expect(within(recettes).getByRole("rowheader", { name: /Formations/ })).toBeInTheDocument();
    expect(within(recettes).getByLabelText("Budget de Formations, en euros")).toHaveValue("8000");
    const depenses = screen.getByTestId("tableau-expense");
    expect(within(depenses).getByText("hors budget")).toBeInTheDocument();
    expect(within(depenses).getByRole("button", { name: /Budgéter Réparations à/ })).toBeInTheDocument();
    expect(document.body.textContent).not.toContain("—");
  });

  it("pas encore de budget : pré-remplir, puis le focus va à l'état du budget", async () => {
    const appels = stub({ vue: VIDE, geste: () => reponse(VUE, "Budget pré-rempli avec le réalisé 2025.") });
    renderPage();
    const vide = await screen.findByTestId("vide");
    fireEvent.click(within(vide).getByRole("button", { name: "Pré-remplir avec le réalisé 2025" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget pré-rempli"));
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administratif/budget");
    expect(JSON.parse(post.body!)).toEqual({ structure_id: 1, annee: 2026, preremplir: true });
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Brouillon" })).toHaveFocus());
  });

  it("corriger un montant : il part en quittant le champ ; un refus est annoncé sans voler le focus", async () => {
    const appels = stub({ geste: (_u, _m, body) => (JSON.parse(body).montant === "1.234" ? refus("invalid_amount", "Ce montant ne se lit pas.") : reponse(VUE, "Montant enregistré.")) });
    renderPage();
    const champ = await screen.findByLabelText("Budget de Formations, en euros");
    fireEvent.change(champ, { target: { value: "1.234" } });
    fireEvent.blur(champ);
    const alerte = await screen.findByRole("alert");
    expect(alerte).toHaveTextContent("Ce montant ne se lit pas.");
    expect(alerte).not.toHaveFocus();
    expect(champ).toHaveAttribute("aria-invalid", "true");
    const patch = appels.find((a) => a.method === "PATCH")!;
    expect(patch.url).toBe("/api/v1/my/administratif/budget/lignes/1");
    expect(JSON.parse(patch.body!)).toEqual({ montant: "1.234" });

    fireEvent.change(champ, { target: { value: "9 000,50" } });
    fireEvent.submit(champ.closest("form")!);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Montant enregistré."));
  });

  it("budgéter un hors budget : la ligne naît au réalisé, le focus va à son montant", async () => {
    const apres: VueBudget = { ...VUE, budget: { ...BUDGET, sections: [BUDGET.sections[0]!, { ...BUDGET.sections[1]!, lignes: [REPARATIONS] }] } };
    const appels = stub({ geste: () => reponse(apres, "Ligne ajoutée.", 2) });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: /Budgéter Réparations à/ }));
    const champ = await screen.findByLabelText("Budget de Réparations, en euros");
    await waitFor(() => expect(champ).toHaveFocus());
    expect(JSON.parse(appels.find((a) => a.method === "POST")!.body!)).toEqual({ sens: "expense", pole_id: "3", categorie: "Réparations", montant: "300" });
  });

  it("retirer une ligne : une confirmation, puis le focus ne tombe pas", async () => {
    const apres: VueBudget = { ...VUE, budget: { ...BUDGET, sections: [{ ...BUDGET.sections[0]!, lignes: [] }, BUDGET.sections[1]!] } };
    const appels = stub({ geste: () => reponse(apres, "Ligne retirée.") });
    renderPage();
    fireEvent.click(await screen.findByRole("button", { name: "Retirer la ligne Formations" }));
    const oui = screen.getByRole("button", { name: "Oui, retirer" });
    await waitFor(() => expect(oui).toHaveFocus());
    expect(oui).toHaveAccessibleDescription(FORMATIONS.confirmation_retrait!);
    fireEvent.click(oui);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Ligne retirée."));
    expect(appels.find((a) => a.method === "DELETE")!.url).toBe("/api/v1/my/administratif/budget/lignes/1");
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Recettes" })).toHaveFocus());
    expect(document.activeElement).not.toBe(document.body);
  });

  it("ajouter une ligne : le montant est exigé, puis il part avec le sens, le pôle et la catégorie", async () => {
    const appels = stub({ geste: () => reponse(VUE, "Ligne ajoutée.", 9) });
    renderPage();
    const form = await screen.findByTestId("nouvelle-ligne");
    fireEvent.click(within(form).getByRole("radio", { name: "Recette" }));
    fireEvent.change(within(form).getByLabelText("Catégorie"), { target: { value: "Formations" } });
    const champ = within(form).getByLabelText("Budget, en euros");
    for (const _ of [1, 2]) {
      within(form).getByRole("button", { name: "Ajouter la ligne" }).focus();
      fireEvent.click(within(form).getByRole("button", { name: "Ajouter la ligne" }));
      expect(await within(form).findByRole("alert")).toHaveTextContent("Indique le montant");
      await waitFor(() => expect(champ).toHaveFocus());
      expect(champ).toHaveAccessibleDescription("Indique le montant budgété, en euros.");
    }
    expect(appels.some((a) => a.method === "POST")).toBe(false);
    fireEvent.change(within(form).getByLabelText("Budget, en euros"), { target: { value: "1.234,50" } });
    fireEvent.click(within(form).getByRole("button", { name: "Ajouter la ligne" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Ligne ajoutée."));
    const post = appels.find((a) => a.method === "POST")!;
    expect(post.url).toBe("/api/v1/my/administratif/budget/4/lignes");
    expect(JSON.parse(post.body!)).toEqual({ sens: "revenue", pole_id: null, categorie: "Formations", montant: "1.234,50" });
  });

  it("approuver : l'AG se choisit, puis le budget figé n'offre plus de champ", async () => {
    const appels = stub({ geste: () => reponse(APPROUVE, "Budget approuvé : il est figé.") });
    renderPage();
    const bloc = await screen.findByTestId("approbation");
    const bouton = within(bloc).getByRole("button", { name: "Approuvé par cette AG" });
    fireEvent.click(bouton);
    const premiere = await within(bloc).findByRole("alert");
    expect(premiere).toHaveTextContent("Choisis l'AG");
    await waitFor(() => expect(premiere).toHaveFocus());
    // Une seconde fois : le refus revient dans la page et reprend le focus.
    bouton.focus();
    fireEvent.click(bouton);
    await waitFor(() => expect(within(bloc).getByRole("alert")).toHaveFocus());
    expect(within(bloc).getByRole("alert")).not.toBe(premiere);
    const choix = within(bloc).getByRole("combobox", { name: "L'AG qui l'a approuvé" });
    expect(choix).toHaveAttribute("aria-invalid", "true");
    fireEvent.focus(choix);
    fireEvent.change(choix, { target: { value: "ordinaire" } });
    fireEvent.click(await within(bloc).findByRole("option", { name: "AG ordinaire" }));
    expect(within(bloc).queryByRole("alert")).not.toBeInTheDocument();
    expect(choix).not.toHaveAttribute("aria-invalid", "true");
    fireEvent.click(within(bloc).getByRole("button", { name: "Approuvé par cette AG" }));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget approuvé"));
    expect(JSON.parse(appels.find((a) => a.method === "PATCH")!.body!)).toEqual({ assemblee_id: "5" });
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Approuvé" })).toHaveFocus());
    expect(screen.queryByLabelText("Budget de Formations, en euros")).not.toBeInTheDocument();
    expect(screen.queryByTestId("nouvelle-ligne")).not.toBeInTheDocument();
    expect(screen.getByLabelText("Notes du budget")).toHaveAttribute("readonly");
  });

  it("retirer l'approbation demande une confirmation ; Annuler rend le focus", async () => {
    const appels = stub({ vue: APPROUVE, geste: () => reponse(VUE, "Approbation retirée : le budget est de nouveau un brouillon.") });
    renderPage();
    const bloc = await screen.findByTestId("approbation");
    fireEvent.click(within(bloc).getByRole("button", { name: "Retirer l'approbation" }));
    await waitFor(() => expect(within(bloc).getByRole("button", { name: "Oui, retirer l'approbation" })).toHaveFocus());
    fireEvent.click(within(bloc).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(within(bloc).getByRole("button", { name: "Retirer l'approbation" })).toHaveFocus());
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
    fireEvent.click(within(bloc).getByRole("button", { name: "Retirer l'approbation" }));
    fireEvent.click(within(bloc).getByRole("button", { name: "Oui, retirer l'approbation" }));
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Brouillon" })).toHaveFocus());
    expect(appels.find((a) => a.method === "DELETE")!.url).toBe("/api/v1/my/administratif/budget/4/approbation");
  });

  it("remplacer les lignes par le réalisé demande une confirmation", async () => {
    const appels = stub({ geste: () => reponse(VUE, "Budget pré-rempli avec le réalisé 2025.") });
    renderPage();
    const bloc = await screen.findByTestId("notes");
    fireEvent.click(within(bloc).getByRole("button", { name: "Remplacer les lignes par le réalisé 2025" }));
    const oui = within(bloc).getByRole("button", { name: "Oui, remplacer les lignes" });
    expect(oui).toHaveAccessibleDescription(BUDGET.confirmations.preremplir);
    fireEvent.click(oui);
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Budget pré-rempli"));
    expect(JSON.parse(appels.find((a) => a.method === "POST")!.body!)).toEqual({ structure_id: 1, annee: 2026, preremplir: true });
  });

  it("sans la lentille : accès réservé, aucune requête du budget", async () => {
    const appels = stub({ grants: [] });
    renderPage();
    expect((await screen.findAllByText(/réservé/i)).length).toBeGreaterThan(0);
    expect(appels.some((a) => a.url.includes("/my/administratif/budget"))).toBe(false);
  });
});
