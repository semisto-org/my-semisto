import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheFournisseur, LigneFournisseur, ListeFournisseurs } from "../../api/administratif";
import { repondreSommaireVide } from "../../test/sommaireVide";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LIBELLES: Record<string, string> = {
  name: "Nom", role: "Rôle", pieces: "Pièces", depenses: "Dépenses HTVA", recettes: "Recettes HTVA", a_payer: "À payer", derniere: "Dernière pièce",
  membre: "Membre cotisant", semos: "Semos", vat_number: "N° de TVA", email: "E-mail", city: "Ville",
};

const ROLE = { fournisseur: { cle: "fournisseur", libelle: "Fournisseur" }, client: { cle: "client", libelle: "Client" }, les_deux: { cle: "les_deux", libelle: "Les deux" } };

const ligne = (cle: string, name: string, extra: Partial<LigneFournisseur> = {}): LigneFournisseur => ({
  cle, contact_id: cle.startsWith("c") ? Number(cle.slice(1)) : null, name, role: ROLE.fournisseur, pieces: 2, depenses: 10_000, depenses_nb: 2,
  recettes: 0, recettes_nb: 0, a_payer: 0, derniere: "2026-11-20", membre: null, semos: null, vat_number: null, email: null, city: null,
  page: cle.startsWith("c") ? `/app/contacts/${cle.slice(1)}` : null, ...extra,
});

const LISTE: ListeFournisseurs = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [{ cle: "tiers", libelle: "Tiers", entrees: [{ cle: "suppliers", libelle: "Fournisseurs", url: "/app/administration/suppliers?fiscal_year=2026" }] }],
    reglages: [],
  },
  filtres: {
    q: null, roles: [], tri: null, sens: null, actifs: false,
    options: {
      roles: [ROLE.fournisseur, ROLE.client, ROLE.les_deux],
      tris: [{ cle: "depenses", libelle: "Dépenses HTVA" }, { cle: "recettes", libelle: "Recettes HTVA" }, { cle: "a_payer", libelle: "À payer" }, { cle: "derniere", libelle: "Dernière pièce" }],
    },
  },
  colonnes: {
    table: "suppliers",
    ordre: ["name", "role", "pieces", "depenses", "recettes", "a_payer", "derniere", "membre", "semos", "vat_number", "email", "city"],
    masquees: ["email", "city"],
    requises: [],
    defaut: true,
    libelles: LIBELLES,
  },
  lignes: [
    ligne("c3", "Pépinière Exemple", { role: ROLE.les_deux, recettes: 5_000, recettes_nb: 1, a_payer: 12_100, vat_number: "BE0123456749", membre: { etat: "en_ordre", jusquau: "2027-03-31" }, semos: -250 }),
    ligne("n:Papeterie Exemple", "Papeterie Exemple", { pieces: 1, depenses: 1_000, depenses_nb: 1 }),
  ],
  total: 2,
  plafond: 5000,
  tronque: false,
  totaux: { depenses: 11_000, recettes: 5_000, a_payer: 12_100 },
  aucun: false,
};

const FICHE: FicheFournisseur = {
  contact_id: 3, nom: "Pépinière Exemple", role: ROLE.les_deux, premiere_piece: "2026-02-03", derniere_piece: "2026-11-20",
  chiffres: { depenses_ttc: 12_100, depenses_ht: 10_000, depenses_nb: 2, recettes_ttc: 5_000, recettes_ht: 4_132, recettes_nb: 1, a_payer: 12_100, a_payer_nb: 2, a_encaisser: 0, sans_justificatif: 1 },
  facturation: { vat_number: "BE0123456749", email: "compta@pepiniere.exemple.org", phone: "+32 4 000 00 00", adresse: "Rue des Saules 4, 4000 Liège, BE" },
  contact: {
    kind: "organisation", organisation_name: "Pépinière Exemple", first_name: null, last_name: null, vat_number: "BE0123456749",
    email: "compta@pepiniere.exemple.org", street: "Rue des Saules 4", postal_code: "4000", city: "Liège", country: "BE",
  },
  pieces: [
    { type: "recette", id: 9, date: "2026-11-20", libelle: "Atelier", montant_cents: 5_000, url: "/app/administration/revenues?record=9" },
    { type: "depense", id: 7, date: "2026-11-19", libelle: "Plants de haie", montant_cents: 12_100, url: "/app/administration/expenses?record=7" },
  ],
  pieces_total: { depenses: 2, recettes: 1 },
  par_periode: {
    mode: "annee",
    annee: null,
    lignes: [
      { periode: "2026", annee: 2026, depenses_ht: 10_000, depenses_tva: 2_100, depenses_ttc: 12_100, depenses_nb: 1, recettes_ttc: 5_000, recettes_nb: 1 },
      { periode: "2025", annee: 2025, depenses_ht: 5_000, depenses_tva: 1_050, depenses_ttc: 6_050, depenses_nb: 1, recettes_ttc: 0, recettes_nb: 0 },
    ],
    total: { depenses_ht: 15_000, depenses_tva: 3_150, depenses_ttc: 18_150, recettes_ttc: 5_000, pieces: 3 },
  },
  repartition: {
    par_pole: [
      { pole_id: 1, libelle: "Pépinière", couleur: "#2f7d4f", cents: 10_000, nb: 1 },
      { pole_id: null, libelle: "Sans pôle", couleur: "#5b5781", cents: 5_000, nb: 2 },
    ],
    par_categorie: [{ libelle: "Plants", cents: 10_000, nb: 1 }, { libelle: "Sans catégorie", cents: 5_000, nb: 2 }],
  },
  mouvements: {
    a_rapprocher: { total: 1, lignes: [{ id: 41, date: "2026-11-21", contrepartie: "PEPINIERE EXEMPLE SPRL", libelle: "Facture 12", compte: "Triodos", montant_cents: -12_100, url: "/app/administration/reconciliation?record=41&fiscal_year=tous" }] },
    rapproches: { total: 0, lignes: [] },
  },
  annees: [2026, 2025],
  liens: { page: "/app/contacts/3", depenses: "/app/administration/expenses?q=P%C3%A9pini%C3%A8re+Exemple&fiscal_year=tous", recettes: "/app/administration/revenues?q=P%C3%A9pini%C3%A8re+Exemple&fiscal_year=tous",
    a_payer: "/app/administration/expenses?fiscal_year=tous&q=P%C3%A9pini%C3%A8re+Exemple&status=ready_for_payment", sans_justificatif: "/app/administration/expenses?fiscal_year=tous&receipt=manquant&q=P%C3%A9pini%C3%A8re+Exemple" },
};
import { trouverDialogue } from "../../test/attentes";

type Appel = { url: string; method: string; body?: string };

function stub({
  grants = ["administratio"],
  liste = LISTE,
  ficheEnAttente = false,
  refus = false,
  filtree,
}: { grants?: string[]; liste?: ListeFournisseurs; ficheEnAttente?: boolean; refus?: boolean; filtree?: ListeFournisseurs } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (init?.method === "PATCH" && /\/my\/administration\/suppliers\/\d+$/.test(url))
        return refus
          ? ok({ error: { code: "invalid", messages: ["N° de TVA n'est pas valide"], champs: { vat_number: ["n'est pas valide"] } } }, 422)
          : ok({ fournisseur: FICHE });
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/columns/")) return ok({ colonnes: liste.colonnes });
      if (url.includes("/my/administration/suppliers/by-name"))
        return ok({ fournisseur: { ...FICHE, contact_id: null, nom: "Papeterie Exemple", role: ROLE.fournisseur, facturation: null, contact: null, liens: { ...FICHE.liens, page: null }, mouvements: { a_rapprocher: { total: 0, lignes: [] }, rapproches: { total: 0, lignes: [] } } } });
      if (/\/my\/administration\/suppliers\/\d+/.test(url)) return ficheEnAttente ? new Promise(() => {}) : ok({ fournisseur: FICHE });
      if (url.includes("/my/administration/suppliers")) return ok({ administratif_fournisseurs: filtree && url.includes("q=") ? filtree : liste });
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

const entetes = () => within(screen.getByTestId("tableau")).getAllByRole("columnheader").map((h) => h.textContent);

describe("Administratif, Fournisseurs", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le répertoire : colonnes choisies, une ligne par contrepartie, totaux en pied", async () => {
    stub();
    renderPage("/administration/suppliers");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Fournisseurs" })).toBeInTheDocument();
    expect(entetes()).toEqual(["Nom", "Rôle", "Pièces", "Dépenses HTVA", "Recettes HTVA", "À payer", "Dernière pièce", "Membre cotisant", "Semos", "N° de TVA"]);
    const [pepiniere, papeterie] = screen.getAllByTestId("rangee");
    expect(within(pepiniere!).getByRole("link", { name: "Pépinière Exemple" })).toHaveAttribute("href", "/administration/suppliers?contact=3");
    expect(within(pepiniere!).getByText("Les deux")).toBeInTheDocument();
    expect(within(pepiniere!).getByText(/^Oui/)).toBeInTheDocument();
    expect(within(pepiniere!).getByText("−2,5 Semos")).toBeInTheDocument();
    expect(within(pepiniere!).getByText("BE0123456749")).toBeInTheDocument();
    expect(within(papeterie!).getByRole("link", { name: "Papeterie Exemple" })).toHaveAttribute("href", "/administration/suppliers?name=Papeterie+Exemple");
    const pied = screen.getByTestId("pied");
    expect(pied).toHaveTextContent("Total · 2 fournisseurs");
    expect(pied.textContent).toMatch(/121,00\s?€/);
    expect(within(screen.getByRole("navigation", { name: "Sections d'Administratif" })).getByRole("link", { name: /^Fournisseurs/ })).toHaveAttribute("aria-current", "page");
  });

  it("le membre cotisant : en ordre (jusqu'à quand), échue, ou sans cotisation ; le portefeuille Semos se lit en Semos", async () => {
    const [premiere, seconde] = LISTE.lignes;
    const liste: ListeFournisseurs = {
      ...LISTE,
      lignes: [
        { ...premiere!, membre: { etat: "en_ordre", jusquau: "2027-03-31" }, semos: 750 },
        { ...seconde!, name: "Ana Membre", cle: "c8", contact_id: 8, membre: { etat: "echue", jusquau: "2026-01-01" }, semos: 50 },
        { ...seconde!, name: "Notion Exemple", cle: "c9", contact_id: 9, membre: null, semos: null },
      ],
    };
    stub({ liste });
    renderPage("/administration/suppliers");
    await screen.findByTestId("tableau");
    const [en_ordre, echue, sans] = screen.getAllByTestId("rangee");
    expect(within(en_ordre!).getByText(/^Oui/)).toHaveTextContent("Oui (jusqu'au 31/03/2027)");
    expect(within(en_ordre!).getByText("7,5 Semos")).toBeInTheDocument();
    expect(within(echue!).getByText("Échue")).toBeInTheDocument();
    expect(within(echue!).getByText("0,5 Semos")).toBeInTheDocument();
    expect(within(sans!).queryByText(/^Oui/)).toBeNull();
    expect(within(sans!).queryByText("Échue")).toBeNull();
    expect(within(sans!).queryByText(/Semos/)).toBeNull();
  });

  it("les filtres de la v1 : recherche, rôles et tri partent au bouton Filtrer, avec les mêmes paramètres", async () => {
    const appels = stub();
    const router = renderPage("/administration/suppliers?fiscal_year=2026");
    await screen.findByTestId("tableau");
    const avant = appels.length;
    fireEvent.change(screen.getByRole("searchbox"), { target: { value: "papet" } });
    fireEvent.click(screen.getByRole("checkbox", { name: "Client" }));
    fireEvent.click(screen.getByRole("checkbox", { name: "Les deux" }));
    fireEvent.change(screen.getByLabelText("Trier par"), { target: { value: "a_payer" } });
    fireEvent.change(screen.getByLabelText("Sens"), { target: { value: "asc" } });
    expect(appels.length).toBe(avant);
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("q=papet"));
    const p = new URLSearchParams(router.state.location.search);
    expect([p.get("fiscal_year"), p.getAll("roles[]"), p.get("sort"), p.get("direction")]).toEqual(["2026", ["client", "les_deux"], "a_payer", "asc"]);
    await waitFor(() =>
      expect(appels.some((a) => a.url.includes("/my/administration/suppliers?") && a.url.includes("roles%5B%5D=client") && a.url.includes("roles%5B%5D=les_deux") && a.url.includes("sort=a_payer"))).toBe(true),
    );
  });

  it("le tiroir d'un contact : chiffres, facturation, dernières pièces, page complète ; se ferme et rend le focus", async () => {
    const appels = stub();
    const router = renderPage("/administration/suppliers?fiscal_year=2026");
    await screen.findByTestId("tableau");
    const lien = screen.getByRole("link", { name: "Pépinière Exemple" });
    lien.focus();
    fireEvent.click(lien);
    const fiche = await screen.findByTestId("fiche-fournisseur");
    expect(screen.getByRole("dialog", { name: "Pépinière Exemple" })).toBeInTheDocument();
    expect(appels.some((a) => a.url.includes("/my/administration/suppliers/3?fiscal_year=2026"))).toBe(true);
    expect(within(fiche).getByText(/Dépenses TTC · 2 pièces/)).toBeInTheDocument();
    expect(within(fiche).getByText("1 dépense sans justificatif.")).toBeInTheDocument();
    expect(within(fiche).getByText("compta@pepiniere.exemple.org")).toBeInTheDocument();
    expect(within(fiche).getByText("Rue des Saules 4, 4000 Liège, BE")).toBeInTheDocument();
    // Une dépense et une recette s'ouvrent dans leur tiroir React.
    expect(within(fiche).getByRole("link", { name: /Plants de haie/ })).toHaveAttribute("href", "/administration/expenses?record=7");
    expect(within(fiche).getByRole("link", { name: /Atelier/ })).toHaveAttribute("href", "/administration/revenues?record=9");
    expect(within(fiche).getByRole("link", { name: "Fiche du contact" })).toHaveAttribute("href", "/contacts/3");
    expect(screen.getAllByTestId("rangee")[0]).toHaveAttribute("aria-current", "true");

    fireEvent.click(within(fiche).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?fiscal_year=2026"));
    await waitFor(() => expect(screen.queryByTestId("fiche-fournisseur")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Pépinière Exemple" })));
  });

  it("le tiroir : le téléphone du contact (lien tel:), les indicateurs d'aujourd'hui mènent à leur liste, la TVA et le HTVA se lisent", async () => {
    stub();
    renderPage("/administration/suppliers?contact=3&fiscal_year=tous");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    expect(within(fiche).getByRole("link", { name: "+32 4 000 00 00" })).toHaveAttribute("href", "tel:+3240000000");
    const aPayer = within(fiche).getByRole("link", { name: /2 factures à payer/ });
    expect(aPayer.getAttribute("href")).toContain("status=ready_for_payment");
    expect(aPayer.getAttribute("href")).toContain("/administration/expenses?");
    expect(within(fiche).getByRole("link", { name: "1 dépense sans justificatif." }).getAttribute("href")).toContain("receipt=manquant");
    expect(within(fiche).getByTestId("fournisseur-dont-tva")).toHaveTextContent(/dont 21,00\s?€ de TVA/);
    expect(within(fiche).getByTestId("fournisseur-recettes-htva")).toHaveTextContent(/41,32\s?€ HTVA/);
  });

  it("le tiroir sans exercice dans l'adresse marque l'année lue ; chaque année du tableau est un lien", async () => {
    const lue = { ...FICHE, par_periode: { ...FICHE.par_periode, annee: 2026 } };
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      if (url.endsWith("/me")) return ok(me(["administratio"]));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/columns/")) return ok({ colonnes: LISTE.colonnes });
      if (/\/my\/administration\/suppliers\/\d+/.test(url)) return ok({ fournisseur: lue });
      return ok({ administratif_fournisseurs: LISTE });
    }));
    renderPage("/administration/suppliers?contact=3");
    const nav = await screen.findByRole("navigation", { name: "Période du fournisseur" });
    expect(within(nav).getByRole("link", { name: "2026" })).toHaveAttribute("aria-current", "page");
    const periode = screen.getByTestId("fournisseur-par-periode");
    expect(within(periode).getByRole("link", { name: "2025" })).toHaveAttribute("href", "/administration/suppliers?contact=3&fiscal_year=2025");
  });

  // Ce que montrait la page v1 d'un fournisseur (suppliers#show, redirigée vers ce tiroir).
  it("le tiroir porte la ventilation par année, par pôle et par catégorie de la page v1", async () => {
    stub();
    renderPage("/administration/suppliers?contact=3&fiscal_year=tous");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    const periode = within(fiche).getByTestId("fournisseur-par-periode");
    expect(within(periode).getByRole("heading", { name: "Par année" })).toBeInTheDocument();
    const lignes = within(periode).getAllByTestId("fournisseur-periode-ligne");
    expect(lignes.map((l) => within(l).getByRole("rowheader").textContent)).toEqual(["2026", "2025"]);
    expect(lignes[0]!.textContent).toMatch(/100,00\s?€.*21,00\s?€.*121,00\s?€.*50,00\s?€/);
    expect(within(periode).getByRole("columnheader", { name: "Recettes TTC" })).toBeInTheDocument();
    expect(periode.querySelector("tfoot")!.textContent).toMatch(/181,50\s?€/);
    const pole = within(fiche).getByTestId("fournisseur-par-pole");
    expect(within(pole).getAllByRole("listitem").map((l) => l.textContent)).toEqual([expect.stringMatching(/^Pépinière · 1100,00\s?€$/), expect.stringMatching(/^Sans pôle · 250,00\s?€$/)]);
    expect(within(fiche).getByText("Une dépense posée sur plusieurs pôles s'y partage à parts égales.")).toBeInTheDocument();
    expect(within(fiche).getByTestId("fournisseur-par-categorie")).toHaveTextContent("Sans catégorie");
  });

  it("un exercice choisi passe au détail par trimestre ; les années du fournisseur se choisissent dans le tiroir", async () => {
    const trimestres = { ...FICHE, par_periode: { mode: "trimestre" as const, annee: 2026, lignes: [{ ...FICHE.par_periode.lignes[0]!, periode: "T1", annee: null }], total: null } };
    stub();
    const router = renderPage("/administration/suppliers?contact=3&fiscal_year=2026");
    await screen.findByTestId("fiche-fournisseur");
    const nav = screen.getByRole("navigation", { name: "Période du fournisseur" });
    expect(within(nav).getByRole("link", { name: "2026" })).toHaveAttribute("aria-current", "page");
    expect(within(nav).getByRole("link", { name: "2025" })).toHaveAttribute("href", "/administration/suppliers?contact=3&fiscal_year=2025");
    fireEvent.click(within(nav).getByRole("link", { name: "Tout" }));
    await waitFor(() => expect(router.state.location.search).toContain("fiscal_year=tous"));
    cleanup();
    vi.unstubAllGlobals();
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      if (url.endsWith("/me")) return ok(me(["administratio"]));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/columns/")) return ok({ colonnes: LISTE.colonnes });
      if (/\/my\/administration\/suppliers\/\d+/.test(url)) return ok({ fournisseur: trimestres });
      return ok({ administratif_fournisseurs: LISTE });
    }));
    renderPage("/administration/suppliers?contact=3&fiscal_year=2026");
    const periode = await screen.findByTestId("fournisseur-par-periode");
    expect(within(periode).getByRole("heading", { name: "Par trimestre (2026)" })).toBeInTheDocument();
    expect(within(periode).getByRole("rowheader", { name: "T1" })).toBeInTheDocument();
  });

  it("le tiroir liste les mouvements bancaires à rapprocher, avec le lien vers le rapprochement", async () => {
    stub();
    renderPage("/administration/suppliers?contact=3");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    const attente = within(fiche).getByTestId("fournisseur-mouvements-a-rapprocher");
    const [mouvement] = within(attente).getAllByTestId("fournisseur-mouvement");
    expect(mouvement).toHaveTextContent("PEPINIERE EXEMPLE SPRL");
    expect(mouvement).toHaveTextContent("Triodos · Facture 12");
    expect(within(mouvement!).getByRole("link", { name: /Rapprocher/ })).toHaveAttribute("href", "/administration/reconciliation?record=41&fiscal_year=tous");
    expect(within(fiche).getByTestId("fournisseur-mouvements-rapproches")).toHaveTextContent("Aucun mouvement bancaire rapproché sur cette période.");
  });

  it("la liste des pièces est complète, par sorte, et renvoie à la liste au-delà de ce qu'elle porte", async () => {
    stub();
    renderPage("/administration/suppliers?contact=3");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    // 2 dépenses au total mais une seule portée : le lien mène à la liste filtrée sur le nom.
    const depenses = within(fiche).getByTestId("fournisseur-depenses");
    expect(within(depenses).getByRole("link", { name: "Voir les 2 dans la liste" })).toHaveAttribute("href", expect.stringContaining("/administration/expenses?q="));
    expect(within(fiche).getByTestId("fournisseur-recettes")).not.toHaveTextContent("Voir les");
  });

  it("un fournisseur sans pièce sur la période le dit, sans tableau vide", async () => {
    const vide = { ...FICHE, chiffres: { ...FICHE.chiffres, depenses_nb: 0, recettes_nb: 0 }, pieces: [], pieces_total: { depenses: 0, recettes: 0 }, mouvements: { a_rapprocher: { total: 0, lignes: [] }, rapproches: { total: 0, lignes: [] } } };
    vi.stubGlobal("fetch", vi.fn().mockImplementation((url: string) => {
      const ok = (corps: unknown) => Promise.resolve(new Response(JSON.stringify(corps), { status: 200 }));
      if (url.endsWith("/me")) return ok(me(["administratio"]));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administration/columns/")) return ok({ colonnes: LISTE.colonnes });
      if (/\/my\/administration\/suppliers\/\d+/.test(url)) return ok({ fournisseur: vide });
      return ok({ administratif_fournisseurs: LISTE });
    }));
    renderPage("/administration/suppliers?contact=3");
    expect(await screen.findByTestId("fournisseur-vide")).toHaveTextContent("Aucune pièce pour ce fournisseur sur cette période.");
    expect(screen.queryByTestId("fournisseur-par-periode")).toBeNull();
    expect(screen.queryByTestId("fournisseur-mouvements")).toBeNull();
    expect(screen.queryByTestId("fournisseur-depenses")).toBeNull();
    expect(screen.queryByTestId("fournisseur-recettes")).toBeNull();
  });

  it("le tiroir d'un nom tapé : la fiche par nom, sans facturation", async () => {
    const appels = stub();
    renderPage("/administration/suppliers?name=Papeterie+Exemple");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    expect(appels.some((a) => a.url.includes("/my/administration/suppliers/by-name?name=Papeterie+Exemple"))).toBe(true);
    expect(within(fiche).getByText("Nom tapé sur des pièces")).toBeInTheDocument();
    expect(within(fiche).queryByText("Facturation")).toBeNull();
    expect(screen.getAllByTestId("rangee")[1]).toHaveAttribute("aria-current", "true");
  });

  it("le tiroir porte le nom de la rangée pendant le chargement", async () => {
    stub({ ficheEnAttente: true });
    renderPage("/administration/suppliers");
    await screen.findByTestId("tableau");
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByText("Les deux"));
    expect(await trouverDialogue("Pépinière Exemple")).toBeInTheDocument();
    expect(screen.getByText("Chargement…")).toBeInTheDocument();
  });

  it("au-delà du plafond, la liste le dit ; une liste vide le dit aussi", async () => {
    stub({ liste: { ...LISTE, tronque: true, total: 6200 } });
    renderPage("/administration/suppliers");
    expect(await screen.findByTestId("plafond")).toHaveTextContent(/5\s000 premiers fournisseurs sont affichés, sur 6\s200/);
    cleanup();
    vi.unstubAllGlobals();
    stub({ liste: { ...LISTE, lignes: [], total: 0, filtres: { ...LISTE.filtres, q: "zzz", actifs: true } } });
    renderPage("/administration/suppliers?q=zzz");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucun fournisseur ne correspond à ces filtres.");
  });

  it("Réinitialiser les filtres : le formulaire suit l'adresse, et le focus va à la recherche", async () => {
    stub({ filtree: { ...LISTE, filtres: { ...LISTE.filtres, q: "pep", roles: ["client"], actifs: true } } });
    const router = renderPage("/administration/suppliers?q=pep&roles%5B%5D=client");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("checkbox", { name: "Client" })).toBeChecked();
    const lien = await screen.findByRole("link", { name: "Réinitialiser les filtres" });
    fireEvent.click(lien);
    await waitFor(() => expect(router.state.location.search).toBe(""));
    // Pendant la relecture, la liste affichée est encore la filtrée : le formulaire, lui, suit déjà l'adresse.
    expect(screen.getByRole("checkbox", { name: "Client" })).not.toBeChecked();
    expect(screen.getByRole("searchbox")).toHaveValue("");
    await waitFor(() => expect(screen.queryByRole("link", { name: "Réinitialiser les filtres" })).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("searchbox")));
  });

  it("le n° de TVA et l'e-mail se corrigent sur place ; un nom tapé n'a pas de cellule", async () => {
    const appels = stub();
    renderPage("/administration/suppliers");
    await screen.findByTestId("tableau");
    const [pepiniere, papeterie] = screen.getAllByTestId("rangee");
    expect(within(papeterie!).queryByRole("button", { name: /modifier n° de tva/ })).toBeNull();
    fireEvent.click(within(pepiniere!).getByRole("button", { name: /modifier n° de tva/ }));
    const panneau = screen.getByRole("group", { name: "Modifier n° de tva" });
    fireEvent.change(within(panneau).getByRole("textbox"), { target: { value: "BE0999999999" } });
    fireEvent.submit(panneau);
    await waitFor(() => expect(appels.some((a) => a.method === "PATCH")).toBe(true));
    const envoi = appels.find((a) => a.method === "PATCH")!;
    expect(envoi.url).toContain("/my/administration/suppliers/3");
    expect(JSON.parse(envoi.body!)).toEqual({ contact: { vat_number: "BE0999999999" } });
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (n° de tva) pour « Pépinière Exemple »."));
  });

  it("le tiroir : « Modifier » la fiche de facturation, puis le focus au titre et l'annonce", async () => {
    const appels = stub();
    renderPage("/administration/suppliers?contact=3");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    fireEvent.click(within(fiche).getByRole("button", { name: "Modifier" }));
    const form = screen.getByRole("form", { name: "Modifier la fiche de facturation" });
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("textbox", { name: "Nom de l'organisation" })));
    fireEvent.change(within(form).getByRole("textbox", { name: "E-mail de facturation" }), { target: { value: "factures@pepiniere.exemple.org" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(screen.queryByRole("form", { name: "Modifier la fiche de facturation" })).toBeNull());
    const corps = JSON.parse(appels.find((a) => a.method === "PATCH")!.body!);
    expect(corps.contact.email).toBe("factures@pepiniere.exemple.org");
    expect(corps.contact.city).toBe("Liège");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("heading", { level: 2, name: "Pépinière Exemple" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Fiche de facturation enregistrée.");
  });

  it("le tiroir : « Annuler » referme le formulaire et rend le focus à « Modifier »", async () => {
    stub();
    renderPage("/administration/suppliers?contact=3");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    const modifier = within(fiche).getByRole("button", { name: "Modifier" });
    fireEvent.click(modifier);
    const form = screen.getByRole("form", { name: "Modifier la fiche de facturation" });
    fireEvent.click(within(form).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(screen.queryByRole("form", { name: "Modifier la fiche de facturation" })).toBeNull());
    expect(document.activeElement).toBe(modifier);
  });

  it("le tiroir : un refus marque le champ et le dit", async () => {
    stub({ refus: true });
    renderPage("/administration/suppliers?contact=3");
    const fiche = await screen.findByTestId("fiche-fournisseur");
    fireEvent.click(within(fiche).getByRole("button", { name: "Modifier" }));
    const form = screen.getByRole("form", { name: "Modifier la fiche de facturation" });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    expect(await within(form).findByRole("alert")).toHaveTextContent("N° de TVA n'est pas valide");
    expect(within(form).getByRole("textbox", { name: /N° de TVA/ })).toHaveAttribute("aria-invalid", "true");
    expect(within(form).getByRole("textbox", { name: /E-mail/ })).not.toHaveAttribute("aria-invalid");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/suppliers");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });
});
