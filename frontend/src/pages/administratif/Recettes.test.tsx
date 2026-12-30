import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheRecette, FormulaireRecette, LigneRecette, ListeRecettes } from "../../api/administratif";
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
  date: "Date", number: "N° pièce", allocation: "Ventilée", pole: "Pôle", amount_excl_vat: "Montant HTVA", category: "Catégorie", name: "Libellé",
  client: "Client", project: "Projet", vat_rate: "TVA", status: "Statut", received_at: "Encaissée le", payment_method: "Mode d'encaissement",
  piece: "Pièce", total_incl_vat: "TTC",
};

const ligne = (id: number, name: string, extra: Partial<LigneRecette> = {}): LigneRecette => ({
  id, date: "2026-11-20", number: `R-2026-${id}`, allocation: false, pole: null, amount_excl_vat: 10_000, category: "Ventes", name,
  client: { nom: "Ferme Exemple", url: "/app/administration/suppliers?contact=3" }, especes: false, project: [], vat_rate: "6 %", multi_taux: false, cloture: null,
  status: { cle: "confirmed", libelle: "À encaisser" }, received_at: null, payment_method: "Virement", total_incl_vat: 10_600, contribution: null,
  piece: { etat: "manquant", nombre: 0, url: null }, rapprochements: 0, comptes: [],
  valeurs: {
    name, category: "Ventes", date: "2026-11-20", received_at: null, contact_id: "3", pole_id: null, project_id: null, plusieurs_projets: false,
    amount_excl_vat: "100,00", total_incl_vat: "106,00", vat_rate: "6", status: "confirmed", payment_method: "bank_transfer",
  },
  ...extra,
});
import { trouverDialogue } from "../../test/attentes";

const LISTE: ListeRecettes = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [
      {
        cle: "pieces",
        libelle: "Pièces",
        entrees: [
          { cle: "expenses", libelle: "Dépenses", url: "/app/administration/expenses?exercice=2026", badge: null },
          { cle: "revenues", libelle: "Recettes", url: "/app/administration/revenues?exercice=2026", badge: 1 },
        ],
      },
    ],
    reglages: [],
  },
  filtres: {
    status: null, q: null, quarter: null, pole_id: null, project_id: null, projet: null, montant_min: null, montant_max: null, justificatif: null, sans_justificatif: 1, actifs: false,
    options: { trimestres: [{ cle: "2026-T4", libelle: "T4 2026" }], poles: [{ cle: "aucun", libelle: "Sans pôle" }], projets_ventiles: false },
  },
  onglets: [
    { cle: null, libelle: "Toutes", nombre: 2 },
    { cle: "confirmed", libelle: "À encaisser", nombre: 1 },
    { cle: "draft", libelle: "Brouillons", nombre: 0 },
    { cle: "received", libelle: "Encaissées", nombre: 1 },
  ],
  colonnes: {
    table: "revenues",
    ordre: ["date", "number", "allocation", "pole", "amount_excl_vat", "category", "name", "client", "project", "vat_rate", "status", "received_at", "payment_method", "piece", "total_incl_vat"],
    masquees: ["allocation", "payment_method"],
    requises: ["name"],
    defaut: true,
    libelles: LIBELLES,
  },
  lignes: [
    ligne(1, "Vente de plants", { contribution: 1_000 }),
    ligne(2, "Comptoir du marché", {
      status: { cle: "received", libelle: "Encaissée" },
      piece: { etat: "interne", nombre: 0, url: null, titre: "Pièce interne : vente du comptoir" },
      client: null,
      especes: true,
    }),
  ],
  total: 2,
  plafond: 5000,
  tronque: false,
  totaux: { amount_excl_vat: 20_000, total_incl_vat: 21_200 },
  aucune: false,
  liens: { nouvelle: "/app/administration/revenues?piece=nouvelle" },
};

const FICHE: FicheRecette = {
  id: 1, numero: "R-2026-1", statut: { cle: "confirmed", libelle: "À encaisser" }, client: { nom: "Ferme Exemple", url: "/app/administration/suppliers?contact=3" },
  especes: false, libelle: "Vente de plants", ttc_cents: 10_600, ht_cents: 10_000, tva_cents: 600, taux: "6 %", contribution_cents: 1_000,
  facture: { libelle: "Facture F-2026-7", url: "/app/administration/invoices?piece=7", avoir: false, envoi: { canal: "Peppol", statut: { cle: "delivered", libelle: "Livrée" } } },
  emettre_facture: null, peppol: false, lignes: [], date: "2026-11-20", date_encaissement: null, mode_encaissement: "Virement", categorie: "Ventes",
  rubrique: null, pole: { id: 4, nom: "Pépinière", couleur: "#88aa44" }, structure: null, inscriptions: false,
  ventilation: [{ projet: "Forêt comestible d'Erpent", montant_cents: 10_000 }], justificatifs: [], justificatif_requis: true, origine_interne: null,
  mouvements: [], soldee: false, comptes: [], verrouillee: false, suppression: { possible: false, motif_requis: true, refus: "facturee" },
  journal: [],
  liens: { page: "/app/administration/revenues?piece=1", dupliquer_facture: "/app/administration/invoices?piece=nouvelle&dupliquer=7" },
};

const FORMULAIRE: FormulaireRecette = {
  valeurs: {
    id: null, name: "", structure_id: "1", status: "draft", contact_id: "", contact: null, category: "", legal_rubric: "", vat_included: false, amount_euros: "", vat_rate: "0",
    pole_id: "", contribution_euros: "", registration_income: false, payment_method: "bank_transfer", date: "2026-12-02", received_at: null, notes: "", notes_html: "",
    lines: [], allocations: [], justificatifs: [], verrouillee: false, peppol: false,
  },
  options: {
    structures: [{ cle: "1", libelle: "Semisto ASBL" }],
    statuts: [
      { cle: "draft", libelle: "Brouillon" },
      { cle: "confirmed", libelle: "À encaisser" },
      { cle: "received", libelle: "Encaissée" },
    ],
    taux: [
      { cle: "0", libelle: "0 %" },
      { cle: "6", libelle: "6 %" },
      { cle: "21", libelle: "21 %" },
    ],
    rubriques: [{ cle: "sales", libelle: "Ventes et prestations" }],
    encaissements: [
      { cle: "bank_transfer", libelle: "Virement" },
      { cle: "cash", libelle: "Espèces" },
    ],
    categories: ["Ventes", "Subsides"],
    poles: [{ cle: "4", libelle: "Pépinière", couleur: "#88aa44" }],
  },
};

const CONTACTS = [
  { cle: "3", libelle: "Ferme Exemple" },
  { cle: "5", libelle: "Pépinière Exemple" },
];
const PROJETS = [
  { libelle: "Design", options: [{ cle: "9", libelle: "Jardin Exemple" }] },
  { libelle: "Standard", options: [{ cle: "10", libelle: "Forêt comestible d'Erpent" }] },
];

type Appel = { url: string; method: string; body?: string };
type Ecriture = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({
  grants = ["administratio"],
  liste = LISTE,
  fiche = FICHE,
  formulaire = FORMULAIRE,
  ecrire,
  listeApres,
  listePour,
  retenus = {},
}: { retenus?: Record<string, string>; grants?: string[]; liste?: ListeRecettes; fiche?: FicheRecette; formulaire?: FormulaireRecette; ecrire?: Ecriture; listeApres?: ListeRecettes; listePour?: (url: string) => ListeRecettes } = {}) {
  const appels: Appel[] = [];
  let ecrit = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (init?.method && init.method !== "GET" && !url.includes("/columns/") && !url.includes("/filters/")) ecrit = true;
      if (init?.method && init.method !== "GET" && ecrire) {
        const r = ecrire(url, init);
        if (r) return r;
      }
      if (url.includes("/my/administration/filters/")) return ok({ filtres: init?.method === "PUT" ? JSON.parse(init.body as string).filtres : retenus });
      if (url.includes("/my/administration/contacts?")) {
        const q = new URL(url, "http://x").searchParams.get("q") ?? "";
        return ok({ contacts: CONTACTS.filter((c) => c.libelle.toLowerCase().includes(q.toLowerCase())) });
      }
      if (url.includes("/my/administration/projects?")) return ok({ groupes: PROJETS });
      if (url.includes("/my/administration/revenues/form")) {
        const id = new URL(url, "http://x").searchParams.get("id");
        return ok({ formulaire: id ? { ...formulaire, valeurs: { ...formulaire.valeurs, id: Number(id), name: "Vente de plants", amount_euros: "100,00" } } : formulaire });
      }
      if (/\/my\/administration\/revenues\/\d+/.test(url)) return ok({ recette: fiche });
      if (url.includes("/my/administration/revenues")) return ok({ administratif_recettes: listePour ? listePour(url) : ecrit && listeApres ? listeApres : liste });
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

const entetes = () =>
  within(screen.getByTestId("tableau"))
    .getAllByRole("columnheader")
    .map((h) => h.textContent)
    .filter((t) => t !== "Ouvrir");

describe("Administratif, Recettes", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : colonnes de la v1, client, contribution sous le TTC, pièce interne nommée", async () => {
    stub();
    renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Recettes" })).toBeInTheDocument();
    expect(entetes()).toEqual(["Date", "N° pièce", "Pôle", "Montant HTVA", "Catégorie", "Libellé", "Client", "Projet", "TVA", "Statut", "Encaissée le", "Pièce", "TTC"]);
    const [plants, comptoir] = screen.getAllByTestId("rangee");
    expect(within(plants!).getByRole("link", { name: "Vente de plants" })).toHaveAttribute("href", "/administration/revenues?piece=1");
    expect(within(plants!).getByRole("link", { name: "Ferme Exemple" })).toHaveAttribute("href", "/administration/suppliers?contact=3");
    expect(within(plants!).getByText(/dont 10,00\s?€ de contribution/)).toBeInTheDocument();
    expect(within(comptoir!).getByText("Espèces")).toBeInTheDocument();
    expect(within(comptoir!).getByText(/Interne/)).toHaveTextContent("Interne (Pièce interne : vente du comptoir)");
    expect(screen.getByTestId("pied")).toHaveTextContent("Total · 2 recettes");
    expect(screen.getByRole("link", { name: "Nouvelle recette" })).toHaveAttribute("href", "/administration/revenues?piece=nouvelle");
    expect(within(screen.getByRole("navigation", { name: "Sections d'Administratif" })).getByRole("link", { name: /^Recettes/ })).toHaveAttribute("aria-current", "page");
  });

  it("les onglets de la v1 : À encaisser, Brouillons, Encaissées", async () => {
    stub();
    const router = renderPage("/administration/revenues?exercice=2026");
    await screen.findByTestId("tableau");
    const onglets = screen.getByRole("navigation", { name: "Statut des recettes" });
    expect(within(onglets).getByRole("link", { name: "Toutes 2" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(within(onglets).getByRole("link", { name: "À encaisser 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?exercice=2026&status=confirmed"));
    expect(screen.getByRole("search", { name: "Filtrer les recettes" })).toBeInTheDocument();
  });

  it("la fiche : sa facture et son envoi Peppol, Dupliquer la facture, la contribution ; une recette facturée ne se supprime pas", async () => {
    stub();
    renderPage("/administration/revenues?piece=1");
    const fiche = await screen.findByTestId("fiche-recette");
    expect(screen.getByRole("dialog", { name: "Vente de plants" })).toBeInTheDocument();
    const facture = within(fiche).getByTestId("facture");
    expect(within(facture).getByRole("link", { name: "Facture F-2026-7" })).toHaveAttribute("href", "/administration/invoices?piece=7");
    expect(facture).toHaveTextContent("Peppol : Livrée");
    expect(within(fiche).getByRole("link", { name: "Dupliquer la facture" })).toHaveAttribute("href", "/administration/invoices?piece=nouvelle&dupliquer=7");
    expect(within(fiche).queryByRole("button", { name: "Dupliquer" })).toBeNull();
    expect(within(fiche).getByText("Contribution au fonctionnement").nextElementSibling?.textContent).toMatch(/10,00\s?€/);
    expect(within(fiche).getByText("Pépinière")).toBeInTheDocument();
    expect(within(fiche).queryByRole("button", { name: "Supprimer la recette" })).toBeNull();
    expect(within(fiche).getByText(/une facture ne s'efface jamais/)).toBeInTheDocument();
  });

  it("sans facture : Émettre une facture, et Dupliquer ouvre une copie dans le tiroir ; une pièce interne n'attend pas de justificatif", async () => {
    stub({
      fiche: { ...FICHE, facture: null, emettre_facture: "/app/administration/invoices?piece=nouvelle&recette=1", origine_interne: "Pièce interne : vente du comptoir", justificatif_requis: false, liens: { ...FICHE.liens, dupliquer_facture: null } },
    });
    const router = renderPage("/administration/revenues?piece=1");
    const fiche = await screen.findByTestId("fiche-recette");
    expect(within(fiche).getByRole("link", { name: "Émettre une facture" })).toHaveAttribute("href", "/administration/invoices?piece=nouvelle&recette=1");
    expect(within(fiche).getByText("Pièce interne : vente du comptoir. Pas de justificatif attendu.")).toBeInTheDocument();
    fireEvent.click(within(fiche).getByRole("button", { name: "Dupliquer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?piece=nouvelle&dupliquer=1"));
    expect(await trouverDialogue("Dupliquer la recette")).toBeInTheDocument();
  });

  it("une cellule se modifie sur place : le pôle part par la liste blanche des recettes", async () => {
    const champs: { url: string; corps: unknown }[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        champs.push({ url, corps: JSON.parse(init.body as string) });
        return Promise.resolve(new Response(JSON.stringify({ ligne: ligne(1, "Vente de plants", { pole: { id: 4, nom: "Pépinière", couleur: "#88aa44" } }) })));
      },
    });
    renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const rangee = screen.getAllByTestId("rangee")[0]!;
    fireEvent.click(within(rangee).getByRole("button", { name: /modifier pôle/ }));
    // Le filtre s'appelle aussi « Pôle » : on cherche dans le panneau.
    const pole = await within(screen.getByTestId("panneau-cellule")).findByRole("combobox", { name: "Pôle" });
    await waitFor(() => expect(within(pole).getByRole("option", { name: "Pépinière" })).toBeInTheDocument());
    fireEvent.change(pole, { target: { value: "4" } });
    expect(champs).toHaveLength(0);
    fireEvent.submit(screen.getByTestId("panneau-cellule"));
    await waitFor(() => expect(champs).toEqual([{ url: "/api/v1/my/administration/revenues/1/field", corps: { field: "pole_id", value: "4" } }]));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (pôle) pour « Vente de plants »."));
  });

  it("une recette d'un exercice clôturé : ses cellules figées le disent (infobulle), seules les libres s'ouvrent", async () => {
    const libres = ["status", "received_at", "payment_method", "project_id", "pole_id"];
    stub({ liste: { ...LISTE, lignes: [ligne(1, "Vente de plants", { cloture: { exercice: "2025", libres } })] } });
    renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const rangee = screen.getAllByTestId("rangee")[0]!;
    expect(within(rangee).queryByRole("button", { name: /modifier catégorie/ })).toBeNull();
    expect(within(rangee).queryByRole("button", { name: /modifier libellé/ })).toBeNull();
    expect(within(rangee).getAllByTitle("Exercice 2025 clôturé : ce champ est figé").length).toBeGreaterThan(0);
    expect(within(rangee).getByRole("button", { name: /modifier pôle/ })).toBeInTheDocument();
    expect(within(rangee).getByRole("button", { name: /modifier statut/ })).toBeInTheDocument();
  });

  it("le client d'une cellule se cherche : flèches, Entrée choisit, Échap rend le choix, Entrée enregistre", async () => {
    const champs: unknown[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        champs.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ ligne: ligne(1, "Vente de plants") })));
      },
    });
    renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const rangee = screen.getAllByTestId("rangee")[0]!;
    fireEvent.click(within(rangee).getByRole("button", { name: "Modifier client" }));
    const panneau = screen.getByTestId("panneau-cellule");
    const champ = await within(panneau).findByRole("combobox", { name: "Client" });
    await waitFor(() => expect(document.activeElement).toBe(champ));
    expect(champ).toHaveValue("Ferme Exemple");
    // La liste s'ouvre d'elle-même, « Aucun client » en tête.
    await within(panneau).findByRole("option", { name: "Pépinière Exemple" });
    expect(within(panneau).getByRole("option", { name: "Aucun client" })).toBeInTheDocument();

    fireEvent.change(champ, { target: { value: "pép" } });
    await waitFor(() => expect(within(panneau).queryByRole("option", { name: "Ferme Exemple" })).toBeNull());
    expect(within(panneau).getByRole("status")).toHaveTextContent("1 résultat");
    // Échap referme la liste et rend le choix, sans fermer le panneau.
    fireEvent.keyDown(champ, { key: "Escape" });
    expect(champ).toHaveValue("Ferme Exemple");
    expect(screen.getByTestId("panneau-cellule")).toBeInTheDocument();

    fireEvent.change(champ, { target: { value: "pép" } });
    await within(panneau).findByRole("option", { name: "Pépinière Exemple" });
    fireEvent.keyDown(champ, { key: "ArrowDown" });
    expect(champ.getAttribute("aria-activedescendant")).toBeTruthy();
    fireEvent.keyDown(champ, { key: "Enter" });
    expect(champ).toHaveValue("Pépinière Exemple");
    expect(champs).toHaveLength(0);
    fireEvent.submit(panneau);
    await waitFor(() => expect(champs).toEqual([{ field: "contact_id", value: "5" }]));
  });

  it("le filtre « Projet ventilé » se cherche, groupé par type de projet", async () => {
    stub({ liste: { ...LISTE, filtres: { ...LISTE.filtres, options: { ...LISTE.filtres.options, projets_ventiles: true } } } });
    const router = renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const champ = screen.getByRole("combobox", { name: "Projet ventilé" });
    fireEvent.click(champ);
    const groupe = await screen.findByRole("group", { name: "Standard" });
    expect(within(groupe).getByRole("option", { name: "Forêt comestible d'Erpent" })).toBeInTheDocument();
    expect(screen.getByRole("group", { name: "Design" })).toBeInTheDocument();
    fireEvent.click(within(groupe).getByRole("option", { name: "Forêt comestible d'Erpent" }));
    expect(champ).toHaveValue("Forêt comestible d'Erpent");
    // Rien ne part avant « Filtrer ».
    expect(router.state.location.search).toBe("");
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("project_id=10"));
  });

  it("« Réinitialiser les filtres » disparaît avec eux : le focus va au champ de recherche", async () => {
    const filtree = { ...LISTE, filtres: { ...LISTE.filtres, q: "zzz", actifs: true }, lignes: [], total: 0 };
    stub({ listePour: (url) => (url.includes("q=zzz") ? filtree : LISTE) });
    const router = renderPage("/administration/revenues?q=zzz");
    const vide = await screen.findByTestId("liste-vide");
    fireEvent.click(within(vide).getByRole("link", { name: "Réinitialiser les filtres" }));
    await waitFor(() => expect(router.state.location.search).not.toContain("q=zzz"));
    await screen.findByTestId("tableau");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("searchbox", { name: "Recherche" })));
    // Le formulaire suit l'adresse, pas la réponse précédente encore affichée.
    expect(screen.getByRole("searchbox", { name: "Recherche" })).toHaveValue("");
  });

  it("Nouvelle recette : client, montant TVA comprise avec ses milliers, contribution, puis la fiche", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      ecrire: (url, init) => {
        if (!/\/my\/administration\/revenues$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ recette: { ...FICHE, id: 42, libelle: "Subside 2026" } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouvelle recette" }));
    const formulaire = await screen.findByTestId("formulaire-recette");
    expect(screen.getByRole("dialog", { name: "Nouvelle recette" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(within(formulaire).getByRole("textbox", { name: "Objet" })));
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Objet" }), { target: { value: "Subside 2026" } });
    // Le client se cherche : on tape, l'API répond, Entrée choisit sans rien envoyer.
    const client = within(formulaire).getByRole("combobox", { name: "Client ou payeur" });
    fireEvent.change(client, { target: { value: "ferme" } });
    await within(formulaire).findByRole("option", { name: "Ferme Exemple" });
    fireEvent.keyDown(client, { key: "Enter" });
    expect(client).toHaveValue("Ferme Exemple");
    expect(client).toHaveAttribute("aria-expanded", "false");
    expect(envois).toHaveLength(0);
    const montant = within(formulaire).getByRole("textbox", { name: "Montant, en euros" });
    expect(montant).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(montant, { target: { value: "12.345,67" } });
    fireEvent.click(within(formulaire).getByRole("radio", { name: "TVA comprise" }));
    const contribution = within(formulaire).getByRole("textbox", { name: /Contribution au fonctionnement/ });
    expect(contribution).toHaveAttribute("type", "text");
    fireEvent.change(contribution, { target: { value: "1 234,56" } });
    expect(within(formulaire).getByRole("combobox", { name: "Rubrique des comptes annuels" })).toHaveValue("");
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]).toMatchObject({
      name: "Subside 2026", contact_id: "3", amount_euros: "12.345,67", vat_included: true, vat_rate: "0", contribution_euros: "1 234,56", legal_rubric: "", status: "draft",
    });
    await waitFor(() => expect(router.state.location.search).toBe("?piece=42"));
    expect(await screen.findByTestId("fiche-recette")).toBeInTheDocument();
    expect(screen.getByTestId("annonce")).toHaveTextContent("Recette « Subside 2026 » créée.");
  });

  it("des notes que l'éditeur ne sait pas garder : lecture seule avec son message, notes jamais envoyées", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      formulaire: { ...FORMULAIRE, valeurs: { ...FORMULAIRE.valeurs, notes_html: "<p>Avant</p>", notes_editable: false } },
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/revenues\/1$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ recette: FICHE })));
      },
    });
    renderPage("/administration/revenues?piece=1&mode=modifier");
    const formulaire = await screen.findByTestId("formulaire-recette");
    expect(within(formulaire).getByText(/ne sait pas garder/)).toBeInTheDocument();
    expect(formulaire.querySelector("[contenteditable]")).toBeNull();
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Objet" }), { target: { value: "Vente de plants bis" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]).toMatchObject({ name: "Vente de plants bis" });
    expect(envois[0]).not.toHaveProperty("notes_html");
    expect(envois[0]).not.toHaveProperty("notes");
  });

  it("une recette d'un exercice clôturé : seuls l'encaissement et l'affectation partent", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      formulaire: { ...FORMULAIRE, valeurs: { ...FORMULAIRE.valeurs, verrouillee: true } },
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/revenues\/1$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ recette: FICHE })));
      },
    });
    renderPage("/administration/revenues?piece=1&mode=modifier");
    const formulaire = await screen.findByTestId("formulaire-recette");
    expect(within(formulaire).getByText(/exercice clôturé/)).toBeInTheDocument();
    expect(within(formulaire).getByRole("textbox", { name: "Objet" })).toBeDisabled();
    expect(within(formulaire).getByRole("textbox", { name: "Montant, en euros" })).toBeDisabled();
    fireEvent.change(within(formulaire).getByRole("combobox", { name: "Statut" }), { target: { value: "received" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]).toMatchObject({ status: "received", payment_method: "bank_transfer" });
    expect(envois[0]).not.toHaveProperty("name");
    expect(envois[0]).not.toHaveProperty("amount_euros");
    expect(envois[0]).not.toHaveProperty("lines_attributes");
  });

  it("Supprimer une recette : le motif part, le focus va à la rangée voisine", async () => {
    const suppressions: string[] = [];
    stub({
      fiche: { ...FICHE, facture: null, suppression: { possible: true, motif_requis: true, refus: null } },
      listeApres: { ...LISTE, lignes: [LISTE.lignes[1]!], total: 1 },
      ecrire: (url, init) => {
        if (init.method !== "DELETE" || !/revenues\/1$/.test(url)) return undefined;
        suppressions.push(init.body as string);
        return Promise.resolve(new Response(null, { status: 204 }));
      },
    });
    renderPage("/administration/revenues?piece=1");
    const fiche = await screen.findByTestId("fiche-recette");
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer la recette" }));
    const motif = within(fiche).getByRole("textbox", { name: /Motif de la suppression/ });
    await waitFor(() => expect(document.activeElement).toBe(motif));
    fireEvent.change(motif, { target: { value: "Doublon" } });
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(suppressions).toEqual([JSON.stringify({ reason: "Doublon" })]));
    await waitFor(() => expect(screen.queryByTestId("fiche-recette")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Comptoir du marché »" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Recette « Vente de plants » supprimée.");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/revenues");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });

  it("les filtres retenus (mémoire partagée avec la v1) : rétablis sur l'adresse nue, retenus quand on filtre", async () => {
    const appels = stub({ retenus: { pole_id: "4", q: "plants" } });
    const router = renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const p = new URLSearchParams(router.state.location.search);
    expect(p.get("pole_id")).toBe("4");
    expect(p.get("q")).toBe("plants");
    const lectures = appels.filter((a) => a.method === "GET" && /\/my\/administration\/revenues(\?|$)/.test(a.url));
    expect(lectures.every((a) => a.url.includes("q=plants"))).toBe(true);

    await router.navigate("/administration/revenues?status=draft");
    await waitFor(() => expect(appels.some((a) => a.method === "PUT" && a.url.endsWith("/filters/revenues") && JSON.parse(a.body!).filtres.status === "draft")).toBe(true));
  });
});
