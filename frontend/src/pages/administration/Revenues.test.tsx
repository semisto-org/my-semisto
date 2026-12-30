import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { RevenueRecord, RevenueForm, RevenueRow, RevenueList } from "../../api/administration";
import { answerEmptyTableOfContents } from "../../test/emptyTableOfContents";

const me = (grants: string[]) => ({
  me: {
    id: 1, name: "Léa Martin", first_name: "Léa", last_name: "Martin", email: "lea@exemple.org", kind: "member",
    current_hub: { id: 1, name: "Semisto Wallonie" },
    hubs: [{ id: 1, name: "Semisto Wallonie", role: "member", default: true }],
    grants,
  },
});

const LABELS: Record<string, string> = {
  date: "Date", number: "N° pièce", allocation: "Ventilée", pole: "Pôle", amount_excl_vat: "Montant HTVA", category: "Catégorie", name: "Libellé",
  client: "Client", project: "Projet", vat_rate: "TVA", status: "Statut", received_at: "Encaissée le", payment_method: "Mode d'encaissement",
  piece: "Pièce", total_incl_vat: "TTC",
};

const rowOf = (id: number, name: string, extra: Partial<RevenueRow> = {}): RevenueRow => ({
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
import { findDialog } from "../../test/waitFor";

const LIST: RevenueList = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [
      {
        cle: "pieces",
        libelle: "Pièces",
        entrees: [
          { cle: "expenses", libelle: "Dépenses", url: "/app/administration/expenses?fiscal_year=2026", badge: null },
          { cle: "revenues", libelle: "Recettes", url: "/app/administration/revenues?fiscal_year=2026", badge: 1 },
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
    libelles: LABELS,
  },
  lignes: [
    rowOf(1, "Vente de plants", { contribution: 1_000 }),
    rowOf(2, "Comptoir du marché", {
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
  liens: { nouvelle: "/app/administration/revenues?record=new" },
};

const RECORD: RevenueRecord = {
  id: 1, numero: "R-2026-1", statut: { cle: "confirmed", libelle: "À encaisser" }, client: { nom: "Ferme Exemple", url: "/app/administration/suppliers?contact=3" },
  especes: false, libelle: "Vente de plants", ttc_cents: 10_600, ht_cents: 10_000, tva_cents: 600, taux: "6 %", contribution_cents: 1_000,
  facture: { libelle: "Facture F-2026-7", url: "/app/administration/invoices?record=7", avoir: false, envoi: { canal: "Peppol", statut: { cle: "delivered", libelle: "Livrée" } } },
  emettre_facture: null, peppol: false, lignes: [], date: "2026-11-20", date_encaissement: null, mode_encaissement: "Virement", categorie: "Ventes",
  rubrique: null, pole: { id: 4, nom: "Pépinière", couleur: "#88aa44" }, structure: null, inscriptions: false,
  ventilation: [{ projet: "Forêt comestible d'Erpent", montant_cents: 10_000 }], justificatifs: [], justificatif_requis: true, origine_interne: null,
  mouvements: [], soldee: false, comptes: [], verrouillee: false, suppression: { possible: false, motif_requis: true, refus: "facturee" },
  journal: [],
  liens: { page: "/app/administration/revenues?record=1", dupliquer_facture: "/app/administration/invoices?record=new&duplicate=7" },
};

const FORM: RevenueForm = {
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
const PROJECTS = [
  { libelle: "Design", options: [{ cle: "9", libelle: "Jardin Exemple" }] },
  { libelle: "Standard", options: [{ cle: "10", libelle: "Forêt comestible d'Erpent" }] },
];

type Call = { url: string; method: string; body?: string };
type Writing = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({
  grants = ["administratio"],
  liste: list = LIST,
  fiche: record = RECORD,
  formulaire: form = FORM,
  ecrire: write,
  listAfter,
  listFor,
  retained = {},
}: { retained?: Record<string, string>; grants?: string[]; liste?: RevenueList; fiche?: RevenueRecord; formulaire?: RevenueForm; ecrire?: Writing; listAfter?: RevenueList; listFor?: (url: string) => RevenueList } = {}) {
  const calls: Call[] = [];
  let written = false;
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      calls.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (body: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(body), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const tableOfContents = answerEmptyTableOfContents(url);
      if (tableOfContents) return tableOfContents;
      if (init?.method && init.method !== "GET" && !url.includes("/columns/") && !url.includes("/filters/")) written = true;
      if (init?.method && init.method !== "GET" && write) {
        const r = write(url, init);
        if (r) return r;
      }
      if (url.includes("/my/administration/filters/")) return ok({ filtres: init?.method === "PUT" ? JSON.parse(init.body as string).filtres : retained });
      if (url.includes("/my/administration/contacts?")) {
        const q = new URL(url, "http://x").searchParams.get("q") ?? "";
        return ok({ contacts: CONTACTS.filter((c) => c.libelle.toLowerCase().includes(q.toLowerCase())) });
      }
      if (url.includes("/my/administration/projects?")) return ok({ groupes: PROJECTS });
      if (url.includes("/my/administration/revenues/form")) {
        const id = new URL(url, "http://x").searchParams.get("id");
        return ok({ formulaire: id ? { ...form, valeurs: { ...form.valeurs, id: Number(id), name: "Vente de plants", amount_euros: "100,00" } } : form });
      }
      if (/\/my\/administration\/revenues\/\d+/.test(url)) return ok({ recette: record });
      if (url.includes("/my/administration/revenues")) return ok({ administratif_recettes: listFor ? listFor(url) : written && listAfter ? listAfter : list });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

const headers = () =>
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
    expect(headers()).toEqual(["Date", "N° pièce", "Pôle", "Montant HTVA", "Catégorie", "Libellé", "Client", "Projet", "TVA", "Statut", "Encaissée le", "Pièce", "TTC"]);
    const [plants, counterSale] = screen.getAllByTestId("rangee");
    expect(within(plants!).getByRole("link", { name: "Vente de plants" })).toHaveAttribute("href", "/administration/revenues?record=1");
    expect(within(plants!).getByRole("link", { name: "Ferme Exemple" })).toHaveAttribute("href", "/administration/suppliers?contact=3");
    expect(within(plants!).getByText(/dont 10,00\s?€ de contribution/)).toBeInTheDocument();
    expect(within(counterSale!).getByText("Espèces")).toBeInTheDocument();
    expect(within(counterSale!).getByText(/Interne/)).toHaveTextContent("Interne (Pièce interne : vente du comptoir)");
    expect(screen.getByTestId("pied")).toHaveTextContent("Total · 2 recettes");
    expect(screen.getByRole("link", { name: "Nouvelle recette" })).toHaveAttribute("href", "/administration/revenues?record=new");
    expect(within(screen.getByRole("navigation", { name: "Sections d'Administratif" })).getByRole("link", { name: /^Recettes/ })).toHaveAttribute("aria-current", "page");
  });

  it("les onglets de la v1 : À encaisser, Brouillons, Encaissées", async () => {
    stub();
    const router = renderPage("/administration/revenues?fiscal_year=2026");
    await screen.findByTestId("tableau");
    const tabs = screen.getByRole("navigation", { name: "Statut des recettes" });
    expect(within(tabs).getByRole("link", { name: "Toutes 2" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(within(tabs).getByRole("link", { name: "À encaisser 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?fiscal_year=2026&status=confirmed"));
    expect(screen.getByRole("search", { name: "Filtrer les recettes" })).toBeInTheDocument();
  });

  it("la fiche : sa facture et son envoi Peppol, Dupliquer la facture, la contribution ; une recette facturée ne se supprime pas", async () => {
    stub();
    renderPage("/administration/revenues?record=1");
    const record = await screen.findByTestId("fiche-recette");
    expect(screen.getByRole("dialog", { name: "Vente de plants" })).toBeInTheDocument();
    const invoice = within(record).getByTestId("facture");
    expect(within(invoice).getByRole("link", { name: "Facture F-2026-7" })).toHaveAttribute("href", "/administration/invoices?record=7");
    expect(invoice).toHaveTextContent("Peppol : Livrée");
    expect(within(record).getByRole("link", { name: "Dupliquer la facture" })).toHaveAttribute("href", "/administration/invoices?record=new&duplicate=7");
    expect(within(record).queryByRole("button", { name: "Dupliquer" })).toBeNull();
    expect(within(record).getByText("Contribution au fonctionnement").nextElementSibling?.textContent).toMatch(/10,00\s?€/);
    expect(within(record).getByText("Pépinière")).toBeInTheDocument();
    expect(within(record).queryByRole("button", { name: "Supprimer la recette" })).toBeNull();
    expect(within(record).getByText(/une facture ne s'efface jamais/)).toBeInTheDocument();
  });

  it("sans facture : Émettre une facture, et Dupliquer ouvre une copie dans le tiroir ; une pièce interne n'attend pas de justificatif", async () => {
    stub({
      fiche: { ...RECORD, facture: null, emettre_facture: "/app/administration/invoices?record=new&revenue=1", origine_interne: "Pièce interne : vente du comptoir", justificatif_requis: false, liens: { ...RECORD.liens, dupliquer_facture: null } },
    });
    const router = renderPage("/administration/revenues?record=1");
    const record = await screen.findByTestId("fiche-recette");
    expect(within(record).getByRole("link", { name: "Émettre une facture" })).toHaveAttribute("href", "/administration/invoices?record=new&revenue=1");
    expect(within(record).getByText("Pièce interne : vente du comptoir. Pas de justificatif attendu.")).toBeInTheDocument();
    fireEvent.click(within(record).getByRole("button", { name: "Dupliquer" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=new&duplicate=1"));
    expect(await findDialog("Dupliquer la recette")).toBeInTheDocument();
  });

  it("une cellule se modifie sur place : le pôle part par la liste blanche des recettes", async () => {
    const fields: { url: string; corps: unknown }[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        fields.push({ url, corps: JSON.parse(init.body as string) });
        return Promise.resolve(new Response(JSON.stringify({ ligne: rowOf(1, "Vente de plants", { pole: { id: 4, nom: "Pépinière", couleur: "#88aa44" } }) })));
      },
    });
    renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const row = screen.getAllByTestId("rangee")[0]!;
    fireEvent.click(within(row).getByRole("button", { name: /modifier pôle/ }));
    // Le filtre s'appelle aussi « Pôle » : on cherche dans le panneau.
    const pole = await within(screen.getByTestId("panneau-cellule")).findByRole("combobox", { name: "Pôle" });
    await waitFor(() => expect(within(pole).getByRole("option", { name: "Pépinière" })).toBeInTheDocument());
    fireEvent.change(pole, { target: { value: "4" } });
    expect(fields).toHaveLength(0);
    fireEvent.submit(screen.getByTestId("panneau-cellule"));
    await waitFor(() => expect(fields).toEqual([{ url: "/api/v1/my/administration/revenues/1/field", corps: { field: "pole_id", value: "4" } }]));
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (pôle) pour « Vente de plants »."));
  });

  it("une recette d'un exercice clôturé : ses cellules figées le disent (infobulle), seules les libres s'ouvrent", async () => {
    const free = ["status", "received_at", "payment_method", "project_id", "pole_id"];
    stub({ liste: { ...LIST, lignes: [rowOf(1, "Vente de plants", { cloture: { exercice: "2025", libres: free } })] } });
    renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const row = screen.getAllByTestId("rangee")[0]!;
    expect(within(row).queryByRole("button", { name: /modifier catégorie/ })).toBeNull();
    expect(within(row).queryByRole("button", { name: /modifier libellé/ })).toBeNull();
    expect(within(row).getAllByTitle("Exercice 2025 clôturé : ce champ est figé").length).toBeGreaterThan(0);
    expect(within(row).getByRole("button", { name: /modifier pôle/ })).toBeInTheDocument();
    expect(within(row).getByRole("button", { name: /modifier statut/ })).toBeInTheDocument();
  });

  it("le client d'une cellule se cherche : flèches, Entrée choisit, Échap rend le choix, Entrée enregistre", async () => {
    const fields: unknown[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        fields.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ ligne: rowOf(1, "Vente de plants") })));
      },
    });
    renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const row = screen.getAllByTestId("rangee")[0]!;
    fireEvent.click(within(row).getByRole("button", { name: "Modifier client" }));
    const panel = screen.getByTestId("panneau-cellule");
    const field = await within(panel).findByRole("combobox", { name: "Client" });
    await waitFor(() => expect(document.activeElement).toBe(field));
    expect(field).toHaveValue("Ferme Exemple");
    // La liste s'ouvre d'elle-même, « Aucun client » en tête.
    await within(panel).findByRole("option", { name: "Pépinière Exemple" });
    expect(within(panel).getByRole("option", { name: "Aucun client" })).toBeInTheDocument();

    fireEvent.change(field, { target: { value: "pép" } });
    await waitFor(() => expect(within(panel).queryByRole("option", { name: "Ferme Exemple" })).toBeNull());
    expect(within(panel).getByRole("status")).toHaveTextContent("1 résultat");
    // Échap referme la liste et rend le choix, sans fermer le panneau.
    fireEvent.keyDown(field, { key: "Escape" });
    expect(field).toHaveValue("Ferme Exemple");
    expect(screen.getByTestId("panneau-cellule")).toBeInTheDocument();

    fireEvent.change(field, { target: { value: "pép" } });
    await within(panel).findByRole("option", { name: "Pépinière Exemple" });
    fireEvent.keyDown(field, { key: "ArrowDown" });
    expect(field.getAttribute("aria-activedescendant")).toBeTruthy();
    fireEvent.keyDown(field, { key: "Enter" });
    expect(field).toHaveValue("Pépinière Exemple");
    expect(fields).toHaveLength(0);
    fireEvent.submit(panel);
    await waitFor(() => expect(fields).toEqual([{ field: "contact_id", value: "5" }]));
  });

  it("le filtre « Projet ventilé » se cherche, groupé par type de projet", async () => {
    stub({ liste: { ...LIST, filtres: { ...LIST.filtres, options: { ...LIST.filtres.options, projets_ventiles: true } } } });
    const router = renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const field = screen.getByRole("combobox", { name: "Projet ventilé" });
    fireEvent.click(field);
    const group = await screen.findByRole("group", { name: "Standard" });
    expect(within(group).getByRole("option", { name: "Forêt comestible d'Erpent" })).toBeInTheDocument();
    expect(screen.getByRole("group", { name: "Design" })).toBeInTheDocument();
    fireEvent.click(within(group).getByRole("option", { name: "Forêt comestible d'Erpent" }));
    expect(field).toHaveValue("Forêt comestible d'Erpent");
    // Rien ne part avant « Filtrer ».
    expect(router.state.location.search).toBe("");
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("project_id=10"));
  });

  it("« Réinitialiser les filtres » disparaît avec eux : le focus va au champ de recherche", async () => {
    const filtered = { ...LIST, filtres: { ...LIST.filtres, q: "zzz", actifs: true }, lignes: [], total: 0 };
    stub({ listFor: (url) => (url.includes("q=zzz") ? filtered : LIST) });
    const router = renderPage("/administration/revenues?q=zzz");
    const empty = await screen.findByTestId("liste-vide");
    fireEvent.click(within(empty).getByRole("link", { name: "Réinitialiser les filtres" }));
    await waitFor(() => expect(router.state.location.search).not.toContain("q=zzz"));
    await screen.findByTestId("tableau");
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("searchbox", { name: "Recherche" })));
    // Le formulaire suit l'adresse, pas la réponse précédente encore affichée.
    expect(screen.getByRole("searchbox", { name: "Recherche" })).toHaveValue("");
  });

  it("Nouvelle recette : client, montant TVA comprise avec ses milliers, contribution, puis la fiche", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      ecrire: (url, init) => {
        if (!/\/my\/administration\/revenues$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ recette: { ...RECORD, id: 42, libelle: "Subside 2026" } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouvelle recette" }));
    const form = await screen.findByTestId("formulaire-recette");
    expect(screen.getByRole("dialog", { name: "Nouvelle recette" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("textbox", { name: "Objet" })));
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Subside 2026" } });
    // Le client se cherche : on tape, l'API répond, Entrée choisit sans rien envoyer.
    const client = within(form).getByRole("combobox", { name: "Client ou payeur" });
    fireEvent.change(client, { target: { value: "ferme" } });
    await within(form).findByRole("option", { name: "Ferme Exemple" });
    fireEvent.keyDown(client, { key: "Enter" });
    expect(client).toHaveValue("Ferme Exemple");
    expect(client).toHaveAttribute("aria-expanded", "false");
    expect(sendings).toHaveLength(0);
    const amount = within(form).getByRole("textbox", { name: "Montant, en euros" });
    expect(amount).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(amount, { target: { value: "12.345,67" } });
    fireEvent.click(within(form).getByRole("radio", { name: "TVA comprise" }));
    const contribution = within(form).getByRole("textbox", { name: /Contribution au fonctionnement/ });
    expect(contribution).toHaveAttribute("type", "text");
    fireEvent.change(contribution, { target: { value: "1 234,56" } });
    expect(within(form).getByRole("combobox", { name: "Rubrique des comptes annuels" })).toHaveValue("");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]).toMatchObject({
      name: "Subside 2026", contact_id: "3", amount_euros: "12.345,67", vat_included: true, vat_rate: "0", contribution_euros: "1 234,56", legal_rubric: "", status: "draft",
    });
    await waitFor(() => expect(router.state.location.search).toBe("?record=42"));
    expect(await screen.findByTestId("fiche-recette")).toBeInTheDocument();
    expect(screen.getByTestId("annonce")).toHaveTextContent("Recette « Subside 2026 » créée.");
  });

  it("des notes que l'éditeur ne sait pas garder : lecture seule avec son message, notes jamais envoyées", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      formulaire: { ...FORM, valeurs: { ...FORM.valeurs, notes_html: "<p>Avant</p>", notes_editable: false } },
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/revenues\/1$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ recette: RECORD })));
      },
    });
    renderPage("/administration/revenues?record=1&mode=edit");
    const form = await screen.findByTestId("formulaire-recette");
    expect(within(form).getByText(/ne sait pas garder/)).toBeInTheDocument();
    expect(form.querySelector("[contenteditable]")).toBeNull();
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Vente de plants bis" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]).toMatchObject({ name: "Vente de plants bis" });
    expect(sendings[0]).not.toHaveProperty("notes_html");
    expect(sendings[0]).not.toHaveProperty("notes");
  });

  it("une recette d'un exercice clôturé : seuls l'encaissement et l'affectation partent", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      formulaire: { ...FORM, valeurs: { ...FORM.valeurs, verrouillee: true } },
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/revenues\/1$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ recette: RECORD })));
      },
    });
    renderPage("/administration/revenues?record=1&mode=edit");
    const form = await screen.findByTestId("formulaire-recette");
    expect(within(form).getByText(/exercice clôturé/)).toBeInTheDocument();
    expect(within(form).getByRole("textbox", { name: "Objet" })).toBeDisabled();
    expect(within(form).getByRole("textbox", { name: "Montant, en euros" })).toBeDisabled();
    fireEvent.change(within(form).getByRole("combobox", { name: "Statut" }), { target: { value: "received" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]).toMatchObject({ status: "received", payment_method: "bank_transfer" });
    expect(sendings[0]).not.toHaveProperty("name");
    expect(sendings[0]).not.toHaveProperty("amount_euros");
    expect(sendings[0]).not.toHaveProperty("lines_attributes");
  });

  it("Supprimer une recette : le motif part, le focus va à la rangée voisine", async () => {
    const deletions: string[] = [];
    stub({
      fiche: { ...RECORD, facture: null, suppression: { possible: true, motif_requis: true, refus: null } },
      listAfter: { ...LIST, lignes: [LIST.lignes[1]!], total: 1 },
      ecrire: (url, init) => {
        if (init.method !== "DELETE" || !/revenues\/1$/.test(url)) return undefined;
        deletions.push(init.body as string);
        return Promise.resolve(new Response(null, { status: 204 }));
      },
    });
    renderPage("/administration/revenues?record=1");
    const record = await screen.findByTestId("fiche-recette");
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer la recette" }));
    const reason = within(record).getByRole("textbox", { name: /Motif de la suppression/ });
    await waitFor(() => expect(document.activeElement).toBe(reason));
    fireEvent.change(reason, { target: { value: "Doublon" } });
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(deletions).toEqual([JSON.stringify({ reason: "Doublon" })]));
    await waitFor(() => expect(screen.queryByTestId("fiche-recette")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Comptoir du marché »" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Recette « Vente de plants » supprimée.");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/revenues");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });

  it("les filtres retenus (mémoire partagée avec la v1) : rétablis sur l'adresse nue, retenus quand on filtre", async () => {
    const calls = stub({ retained: { pole_id: "4", q: "plants" } });
    const router = renderPage("/administration/revenues");
    await screen.findByTestId("tableau");
    const p = new URLSearchParams(router.state.location.search);
    expect(p.get("pole_id")).toBe("4");
    expect(p.get("q")).toBe("plants");
    const readings = calls.filter((a) => a.method === "GET" && /\/my\/administration\/revenues(\?|$)/.test(a.url));
    expect(readings.every((a) => a.url.includes("q=plants"))).toBe(true);

    await router.navigate("/administration/revenues?status=draft");
    await waitFor(() => expect(calls.some((a) => a.method === "PUT" && a.url.endsWith("/filters/revenues") && JSON.parse(a.body!).filtres.status === "draft")).toBe(true));
  });
});
