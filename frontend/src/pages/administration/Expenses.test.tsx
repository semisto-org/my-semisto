import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { ExpenseRecord, ExpenseForm, ExpenseRow, ExpenseList } from "../../api/administration";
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
  date: "Date", number: "N° pièce", allocation: "Ventilée", supplier: "Fournisseur", name: "Libellé", category: "Catégorie", poles: "Pôles",
  project: "Projet", amount_excl_vat: "Montant HTVA", vat_rate: "TVA", status: "Statut", payment_date: "Payée le", payment_type: "Mode de paiement",
  piece: "Pièce", total_incl_vat: "TTC",
};

const rowOf = (id: number, name: string, extra: Partial<ExpenseRow> = {}): ExpenseRow => ({
  id, date: "2026-11-20", number: `D-2026-${id}`, allocation: false, supplier: { nom: "Pépinière Exemple", url: "/app/administration/suppliers?contact=3" }, especes: false,
  name, category: "Plants", poles: [], project: [], amount_excl_vat: 10_000, vat_rate: "6 %", multi_taux: false, cloture: null,
  status: { cle: "ready_for_payment", libelle: "À payer" }, payment_date: null, payment_type: "Virement",
  piece: { etat: "manquant", nombre: 0, url: null }, rapprochements: 0, comptes: [], total_incl_vat: 10_600,
  valeurs: {
    name, category: "Plants", invoice_date: "2026-11-20", payment_date: null, supplier_contact_id: "3", pole_ids: [], project_id: null, plusieurs_projets: false,
    amount_excl_vat: "100,00", total_incl_vat: "106,00", vat_rate: "6", status: "ready_for_payment", payment_type: "bank_transfer",
  },
  ...extra,
});

const LIST: ExpenseList = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administration" },
    groupes: [{ cle: "pieces", libelle: "Pièces", entrees: [{ cle: "expenses", libelle: "Dépenses", url: "/app/administration/expenses?fiscal_year=2026", badge: 1 }] }],
    reglages: [],
  },
  filtres: {
    status: null, q: null, quarter: null, pole_id: null, project_id: null, projet: null, montant_min: null, montant_max: null, justificatif: null, sans_justificatif: 1, actifs: false,
    options: { trimestres: [{ cle: "2026-T4", libelle: "T4 2026" }], poles: [{ cle: "aucun", libelle: "Sans pôle" }], projets_ventiles: false },
  },
  onglets: [
    { cle: null, libelle: "Tous", nombre: 2 },
    { cle: "ready_for_payment", libelle: "À payer", nombre: 1 },
    { cle: "processing", libelle: "En traitement", nombre: 0 },
    { cle: "planned", libelle: "Planifiées", nombre: 0 },
    { cle: "paid", libelle: "Payées", nombre: 1 },
  ],
  colonnes: {
    table: "expenses",
    ordre: ["date", "number", "allocation", "supplier", "name", "category", "poles", "project", "amount_excl_vat", "vat_rate", "status", "payment_date", "payment_type", "piece", "total_incl_vat"],
    masquees: ["allocation", "amount_excl_vat", "payment_type"],
    requises: ["name"],
    defaut: true,
    libelles: LABELS,
  },
  lignes: [
    rowOf(1, "Plants de haie"),
    rowOf(2, "Papeterie", { status: { cle: "paid", libelle: "Payée" }, piece: { etat: "present", nombre: 2, url: "/rails/active_storage/blobs/x/f.pdf" }, rapprochements: 1, supplier: null, especes: true }),
  ],
  total: 2,
  plafond: 5000,
  tronque: false,
  totaux: { amount_excl_vat: 20_000, total_incl_vat: 21_200 },
  aucune: false,
  peppol_a_traiter: 0,
  liens: { nouvelle: "/app/administration/expenses?record=new", peppol: "/app/administration/peppol" },
};
import { findDialog } from "../../test/waitFor";

const RECORD: ExpenseRecord = {
  id: 1, numero: "D-2026-1", statut: { cle: "ready_for_payment", libelle: "À payer" }, fournisseur: { nom: "Pépinière Exemple", url: "/app/administration/suppliers?contact=3" },
  especes: false, libelle: "Plants de haie", ttc_cents: 10_600, ht_cents: 10_000, tva_cents: 600, taux: "6 %", lignes: [], date_facture: "2026-11-20", date_paiement: null,
  categorie: "Plants", poles: [], structure: null, ventilation: [{ projet: "Forêt comestible d'Erpent", montant_cents: 10_000 }], justificatifs: [], justificatif_requis: true,
  mouvements: [], soldee: false, comptes: [], verrouillee: false, suppression: { possible: true, motif_requis: true, refus: null },
  journal: [
    { id: 7, action: "updated", libelle: "Modifiée", quand: "2026-11-21T10:15:00Z", qui: "Léa Martin", source: "Écran", changements: [{ champ: "Montant HT", avant: "90,00 €", apres: "100,00 €" }], motif: null, documents: [] },
  ],
  liens: { page: "/administratio/expenses/1", modifier: "/administratio/expenses/1/edit", dupliquer: "/administratio/expenses/new?duplicate=1" },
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

const FORM: ExpenseForm = {
  valeurs: {
    id: null, name: "", structure_id: "1", status: "processing", supplier: "", supplier_contact_id: "", supplier_contact: null, vat_included: false, amount_euros: "", vat_rate: "21",
    billing_zone: "belgium", eu_vat_rate: "", supply_nature: "goods", expense_type: "services_and_goods", category: "", pole_ids: [], payment_type: "bank_transfer",
    invoice_date: "2026-12-02", payment_date: null, reimbursed: false, notes: "", notes_html: "", lines: [], allocations: [], justificatifs: [], verrouillee: false,
  },
  options: {
    structures: [{ cle: "1", libelle: "Semisto ASBL" }],
    statuts: [
      { cle: "processing", libelle: "En traitement" },
      { cle: "ready_for_payment", libelle: "À payer" },
      { cle: "paid", libelle: "Payée" },
    ],
    taux: [
      { cle: "6", libelle: "6 %" },
      { cle: "21", libelle: "21 %" },
    ],
    zones: [{ cle: "belgium", libelle: "Belgique" }],
    taux_autoliquidation: [{ cle: "", libelle: "Aucun" }],
    natures: [{ cle: "goods", libelle: "Biens" }],
    types: [{ cle: "services_and_goods", libelle: "Services et biens" }],
    paiements: [{ cle: "bank_transfer", libelle: "Virement" }],
    categories: ["Plants", "Outils"],
    poles: [{ cle: "4", libelle: "Pépinière", couleur: "#88aa44" }],
  },
};

type Writing = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({
  grants = ["administratio"],
  liste: list = LIST,
  pendingRecord = false,
  fiche: record = RECORD,
  ecrire: write,
  listAfter,
  retained = {},
  formValues = {},
  fiches: records,
}: { formValues?: Partial<ExpenseForm["valeurs"]>; fiches?: Record<number, ExpenseRecord>; retained?: Record<string, string>; grants?: string[]; liste?: ExpenseList; pendingRecord?: boolean; fiche?: ExpenseRecord; ecrire?: Writing; listAfter?: ExpenseList } = {}) {
  const calls: Call[] = [];
  // Après une écriture, la liste relue peut changer (une pièce quitte le filtre).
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
      if (url.includes("/my/administration/expenses/form")) {
        const id = new URL(url, "http://x").searchParams.get("id");
        return ok({ formulaire: id ? { ...FORM, valeurs: { ...FORM.valeurs, id: Number(id), name: "Plants de haie", amount_euros: "100,00", ...formValues } } : FORM });
      }
      if (url.includes("/my/administration/columns/")) {
        const body = init?.body ? JSON.parse(init.body as string) : null;
        return ok({ colonnes: body ? { ...list.colonnes, ordre: body.order, masquees: body.hidden, defaut: false } : list.colonnes });
      }
      if (/\/my\/administration\/expenses\/\d+/.test(url)) return pendingRecord ? new Promise(() => {}) : ok({ depense: records?.[Number(url.match(/expenses\/(\d+)/)![1])] ?? record });
      if (url.includes("/my/administration/expenses")) return ok({ administratif_depenses: written && listAfter ? listAfter : list });
      return ok({});
    }),
  );
  return calls;
}

function renderPage(entry: string | { pathname: string; search?: string; state?: unknown }) {
  const router = createMemoryRouter(routes, { initialEntries: [entry] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

// Les en-têtes des colonnes choisies (sans celle de l'icône d'ouverture).
const headers = () =>
  within(screen.getByTestId("tableau"))
    .getAllByRole("columnheader")
    .map((h) => h.textContent)
    .filter((t) => t !== "Ouvrir");

describe("Administratif, Dépenses", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : colonnes visibles dans l'ordre choisi, cellules lisibles, totaux en pied", async () => {
    stub();
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Dépenses" })).toBeInTheDocument();
    expect(headers()).toEqual(["Date", "N° pièce", "Fournisseur", "Libellé", "Catégorie", "Pôles", "Projet", "TVA", "Statut", "Payée le", "Pièce", "TTC"]);
    const [plants, stationery] = screen.getAllByTestId("rangee");
    expect(within(plants!).getByRole("link", { name: "Plants de haie" })).toHaveAttribute("href", "/administration/expenses?record=1");
    expect(within(plants!).getByText("20/11/2026")).toBeInTheDocument();
    expect(within(plants!).getByText("Manquant")).toBeInTheDocument();
    expect(within(stationery!).getByRole("link", { name: /2 justificatifs/ })).toHaveAttribute("target", "_blank");
    expect(within(stationery!).getByText("Espèces")).toBeInTheDocument();
    const footer = screen.getByTestId("pied");
    expect(footer).toHaveTextContent("Total · 2 dépenses");
    expect(footer.textContent).toMatch(/212,00\s?€/);
    expect(screen.getByRole("link", { name: "Nouvelle dépense" })).toHaveAttribute("href", "/administration/expenses?record=new");
    // La barre : l'entrée Dépenses est l'écran courant.
    expect(within(screen.getByRole("navigation", { name: "Sections d'Administratif" })).getByRole("link", { name: /^Dépenses/ })).toHaveAttribute("aria-current", "page");
  });

  it("les onglets et les filtres : des liens et un formulaire, rien ne part en changeant une liste", async () => {
    const calls = stub();
    const router = renderPage("/administration/expenses?fiscal_year=2026");
    await screen.findByTestId("tableau");
    const tabs = screen.getByRole("navigation", { name: "Statut des dépenses" });
    expect(within(tabs).getByRole("link", { name: "Tous 2" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(within(tabs).getByRole("link", { name: "À payer 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?fiscal_year=2026&status=ready_for_payment"));

    const before = calls.length;
    fireEvent.change(screen.getByLabelText("Période"), { target: { value: "2026-T4" } });
    expect(router.state.location.search).toBe("?fiscal_year=2026&status=ready_for_payment");
    fireEvent.change(screen.getByLabelText("Au moins"), { target: { value: "12.345,67" } });
    expect(calls.length).toBe(before);
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("quarter=2026-T4"));
    expect(new URLSearchParams(router.state.location.search).get("amount_min")).toBe("12.345,67");
    await waitFor(() => expect(calls.some((a) => a.url.includes("quarter=2026-T4") && a.url.includes("amount_min="))).toBe(true));

    fireEvent.click(screen.getByRole("link", { name: /Sans justificatif/ }));
    await waitFor(() => expect(router.state.location.search).toContain("receipt=manquant"));
  });

  it("le menu Colonnes : afficher, ordonner, retenu en arrière-plan, annoncé", async () => {
    const calls = stub();
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const button = screen.getByRole("button", { name: /Colonnes/ });
    expect(button).toHaveTextContent("3 masquées");
    fireEvent.click(button);
    fireEvent.click(screen.getByRole("checkbox", { name: "Montant HTVA" }));
    await waitFor(() => expect(headers()).toContain("Montant HTVA"));
    expect(screen.getByRole("checkbox", { name: /Libellé/ })).toBeDisabled();

    const moveUp = screen.getByRole("button", { name: "Monter Libellé" });
    moveUp.focus();
    fireEvent.click(moveUp);
    await waitFor(() => expect(headers().indexOf("Libellé")).toBe(2));
    // Le bouton suit sa colonne : le focus reste dessus.
    expect(document.activeElement).toBe(moveUp);
    expect(screen.getByRole("button", { name: "Monter Date" })).toHaveAttribute("aria-disabled", "true");

    await waitFor(() => expect(screen.getByText("Colonnes enregistrées.")).toBeInTheDocument());
    const sendings = calls.filter((a) => a.method === "PATCH");
    expect(sendings).toHaveLength(2);
    const last = JSON.parse(sendings[1]!.body!);
    expect(last.hidden).toEqual(["allocation", "payment_type"]);
    expect(last.order.indexOf("name")).toBe(3);
  });

  it("la fiche montre les justificatifs en grand (image, PDF), avec des onglets de pièce à partir de deux", async () => {
    const record = {
      ...RECORD,
      justificatif_requis: false,
      justificatifs: [
        { id: 5, nom: "facture.pdf", url: "/rails/active_storage/blobs/a/facture.pdf", type: "application/pdf" },
        { id: 6, nom: "photo.png", url: "/rails/active_storage/blobs/b/photo.png", type: "image/png" },
      ],
    };
    stub({ fiche: record });
    renderPage("/administration/expenses?record=1");
    const viewer = await screen.findByTestId("visionneuse");
    expect(within(viewer).getByTitle("facture.pdf")).toHaveAttribute("src", "/rails/active_storage/blobs/a/facture.pdf");
    fireEvent.click(within(viewer).getByRole("button", { name: "Pièce 2 : photo.png" }));
    expect(within(viewer).getByRole("img", { name: "photo.png" })).toHaveAttribute("src", "/rails/active_storage/blobs/b/photo.png");
    expect(within(viewer).getByRole("button", { name: "Pièce 2 : photo.png" })).toHaveAttribute("aria-pressed", "true");
  });

  it("le tiroir : la fiche s'ouvre par le lien, se ferme par Fermer et rend le focus", async () => {
    stub();
    const router = renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const link = screen.getByRole("link", { name: "Plants de haie" });
    link.focus();
    fireEvent.click(link);
    const record = await screen.findByTestId("fiche-depense");
    expect(screen.getByRole("dialog", { name: "Plants de haie" })).toBeInTheDocument();
    expect(within(record).getByText(/HT 100,00\s?€ · TVA 6,00\s?€ \(6 %\)/)).toBeInTheDocument();
    expect(within(record).getByText("Justificatif manquant.")).toBeInTheDocument();
    expect(within(record).getByText(/Forêt comestible d'Erpent/)).toBeInTheDocument();
    expect(within(record).getByRole("button", { name: "Modifier" })).toBeInTheDocument();
    expect(within(within(record).getByTestId("journal")).getByText("Modifiée")).toBeInTheDocument();
    expect(screen.getAllByTestId("rangee")[0]).toHaveAttribute("aria-current", "true");

    fireEvent.click(within(record).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(screen.queryByTestId("fiche-depense")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Plants de haie" })));
  });

  it("le menu Colonnes se ferme par Échap (sans aller plus loin) et quand le focus le quitte", async () => {
    stub();
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const button = screen.getByRole("button", { name: /Colonnes/ });
    fireEvent.click(button);
    const onDocument = vi.fn();
    document.addEventListener("keydown", onDocument);
    fireEvent.keyDown(screen.getByRole("checkbox", { name: "Date" }), { key: "Escape" });
    document.removeEventListener("keydown", onDocument);
    expect(screen.queryByRole("heading", { name: "Colonnes du tableau" })).toBeNull();
    expect(document.activeElement).toBe(button);
    expect(onDocument).not.toHaveBeenCalled();

    fireEvent.click(button);
    const date = screen.getByRole("checkbox", { name: "Date" });
    // Un déplacement DANS le menu le garde ouvert ; en sortir le ferme.
    fireEvent.blur(date, { relatedTarget: screen.getByRole("button", { name: "Monter Date" }) });
    expect(screen.getByRole("heading", { name: "Colonnes du tableau" })).toBeInTheDocument();
    fireEvent.blur(date, { relatedTarget: screen.getByRole("link", { name: "Plants de haie" }) });
    expect(screen.queryByRole("heading", { name: "Colonnes du tableau" })).toBeNull();
  });

  it("le menu Colonnes : un clic sur le libellé d'une colonne la bascule, le menu reste ouvert", async () => {
    stub();
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("button", { name: /Colonnes/ }));
    const panel = screen.getByRole("heading", { name: "Colonnes du tableau" }).parentElement!;
    const label = within(panel).getByText("Montant HTVA");
    // Comme le navigateur : un clic sur un texte donne le focus à son premier
    // ancêtre focalisable, ou à rien (et le menu se fermerait).
    const target = label.closest<HTMLElement>("[tabindex]");
    fireEvent.blur(screen.getByRole("button", { name: /Colonnes/ }), { relatedTarget: target });
    target?.focus();
    fireEvent.click(label);
    await waitFor(() => expect(headers()).toContain("Montant HTVA"));
    expect(screen.getByRole("heading", { name: "Colonnes du tableau" })).toBeInTheDocument();
    expect(panel).toHaveAttribute("tabindex", "-1");
  });

  it("le pied nomme sa rangée sans effacer le total de la première colonne", async () => {
    const columns = { ...LIST.colonnes, ordre: ["total_incl_vat", ...LIST.colonnes.ordre.filter((c) => c !== "total_incl_vat")] };
    stub({ liste: { ...LIST, colonnes: columns } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const head = within(screen.getByTestId("pied")).getByRole("rowheader");
    expect(head).toHaveTextContent(/Total · 2 dépenses/);
    expect(head).toHaveTextContent(/212,00\s?€/);
  });

  it("le tiroir porte le libellé de la rangée pendant le chargement ; ouvert d'une cellule, il rend le focus au lien de la rangée", async () => {
    stub({ pendingRecord: true });
    const router = renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    (document.activeElement as HTMLElement | null)?.blur();
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByText("D-2026-1"));
    expect(await findDialog("Plants de haie")).toBeInTheDocument();
    expect(screen.getByText("Chargement…")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Plants de haie »" })));
  });

  it("chaque rangée s'ouvre par l'icône en tête ; les comptes rapprochés se lisent par leur logo et leur nom", async () => {
    const stripe = { id: 5, nom: "Stripe", logo: "stripe", fond: "#635bff", lettres: null };
    const cashRegister = { id: 6, nom: "Caisse", logo: "caisse", fond: null, lettres: null };
    stub({ liste: { ...LIST, lignes: [rowOf(1, "Plants de haie", { rapprochements: 2, comptes: [stripe, cashRegister] })] } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("link", { name: "Ouvrir le détail de « Plants de haie »" })).toHaveAttribute("href", "/administration/expenses?record=1");
    const reconciliation = screen.getByTestId("rapprochement");
    expect(reconciliation).toHaveAccessibleName("Rapprochée de 2 mouvements (Stripe et Caisse)");
    expect(reconciliation).toHaveAttribute("href", "/administration/expenses?record=1");
    expect(reconciliation.querySelectorAll("svg[data-logo]")).toHaveLength(2);
  });

  it("une dépense d'un exercice clôturé : ses cellules figées le disent (infobulle), seules les libres s'ouvrent", async () => {
    const free = ["status", "payment_date", "payment_type", "project_id", "pole_id"];
    stub({ liste: { ...LIST, lignes: [rowOf(1, "Plants de haie", { cloture: { exercice: "2025", libres: free } })] } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const row = screen.getAllByTestId("rangee")[0]!;
    expect(within(row).queryByRole("button", { name: /modifier catégorie/ })).toBeNull();
    expect(within(row).queryByRole("button", { name: /modifier date/ })).toBeNull();
    expect(within(row).getAllByTitle("Exercice 2025 clôturé : ce champ est figé").length).toBeGreaterThan(0);
    expect(within(row).getByRole("button", { name: /modifier statut/ })).toBeInTheDocument();
    expect(within(row).getByRole("button", { name: /modifier pôles/ })).toBeInTheDocument();
  });

  it("une cellule se modifie sur place : rien ne part avant Enregistrer, le focus revient, c'est annoncé", async () => {
    const fields: { field: string; value: unknown }[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        const body = JSON.parse(init.body as string);
        fields.push(body);
        return Promise.resolve(new Response(JSON.stringify({ ligne: rowOf(1, "Plants de haie", { category: body.value, status: { cle: "paid", libelle: "Payée" } }) })));
      },
    });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const row = screen.getAllByTestId("rangee")[0]!;

    // Un choix dans une liste n'enregistre rien.
    fireEvent.click(within(row).getByRole("button", { name: /À payer, modifier statut/ }));
    const status = await screen.findByRole("combobox", { name: "Statut" });
    await waitFor(() => expect(document.activeElement).toBe(status));
    fireEvent.change(status, { target: { value: "paid" } });
    expect(fields).toHaveLength(0);
    // Échap annule et rend le focus à la cellule.
    fireEvent.keyDown(status, { key: "Escape" });
    expect(screen.queryByTestId("panneau-cellule")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(within(row).getByRole("button", { name: /À payer, modifier statut/ })));

    const button = within(row).getByRole("button", { name: /Plants, modifier catégorie/ });
    fireEvent.click(button);
    const panel = screen.getByRole("group", { name: "Modifier catégorie" });
    const field = within(panel).getByRole("combobox", { name: "Catégorie" });
    fireEvent.change(field, { target: { value: "Outils" } });
    fireEvent.submit(panel);
    await waitFor(() => expect(fields).toEqual([{ field: "category", value: "Outils" }]));
    await waitFor(() => expect(screen.queryByTestId("panneau-cellule")).toBeNull());
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (catégorie) pour « Plants de haie »."));
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier catégorie/ })));
  });

  it("une cellule refusée garde la saisie et dit pourquoi ; un montant se tape en texte", async () => {
    let answer: (r: Response) => void = () => {};
    stub({
      ecrire: (url) =>
        url.endsWith("/field")
          ? new Promise<Response>((ok) => {
              answer = ok;
            })
          : undefined,
    });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getAllByRole("button", { name: /modifier ttc/ })[0]!);
    const panel = screen.getByRole("group", { name: "Modifier ttc" });
    const amount = within(panel).getByRole("textbox", { name: "TTC" });
    expect(amount).toHaveAttribute("type", "text");
    expect(amount).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(amount, { target: { value: "12.345,67" } });
    fireEvent.submit(panel);
    expect(within(panel).getByRole("button", { name: "Enregistrement…" })).toHaveAttribute("aria-disabled", "true");
    answer(new Response(JSON.stringify({ error: { code: "fiscal_year_closed", messages: ["Exercice 2025 clôturé"], field: "total_incl_vat" } }), { status: 422 }));
    expect(await within(panel).findByRole("alert")).toHaveTextContent("Cet exercice est clôturé");
    expect(amount).toHaveValue("12.345,67");
    expect(amount).toHaveAttribute("aria-invalid", "true");
  });

  it("Nouvelle dépense : le formulaire dans le tiroir, le montant avec ses milliers, puis la fiche", async () => {
    const sendings: { url: string; corps: Record<string, unknown> }[] = [];
    stub({
      ecrire: (url, init) => {
        if (!/\/my\/administration\/expenses$/.test(url)) return undefined;
        sendings.push({ url, corps: JSON.parse(init.body as string) });
        return Promise.resolve(new Response(JSON.stringify({ depense: { ...RECORD, id: 42, libelle: "Godets" } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouvelle dépense" }));
    const form = await screen.findByTestId("formulaire-depense");
    expect(screen.getByRole("dialog", { name: "Nouvelle dépense" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("textbox", { name: "Objet" })));
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
    const amount = within(form).getByRole("textbox", { name: "Montant, en euros" });
    expect(amount).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(amount, { target: { value: "12.345,67" } });
    fireEvent.click(within(form).getByRole("radio", { name: "TVA comprise" }));
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]!.corps).toMatchObject({ name: "Godets", amount_euros: "12.345,67", vat_included: true, vat_rate: "21" });
    await waitFor(() => expect(router.state.location.search).toBe("?record=42"));
    expect(await screen.findByTestId("fiche-depense")).toBeInTheDocument();
    expect(screen.getByTestId("annonce")).toHaveTextContent("Dépense « Godets » créée.");
  });

  it("Créer la dépense depuis un mouvement : le formulaire est lu avec le mouvement, la dépense est créée puis rapprochée, et on revient au rapprochement", async () => {
    const calls = stub({
      ecrire: (url, init) =>
        init.method === "POST" && /\/my\/administration\/expenses$/.test(url)
          ? Promise.resolve(new Response(JSON.stringify({ depense: { ...RECORD, id: 42, libelle: "Godets" } }), { status: 201 }))
          : undefined,
    });
    const router = renderPage("/administration/expenses?record=new&from=5");
    const form = await screen.findByTestId("formulaire-depense");
    expect(calls.some((a) => a.url.includes("/expenses/form") && a.url.includes("from_transaction=5"))).toBe(true);
    expect(screen.getByRole("dialog", { name: "Nouvelle dépense depuis un mouvement" })).toBeInTheDocument();
    expect(screen.getByTestId("depuis-mouvement")).toBeInTheDocument();
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "12,50" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/5/reconcile"))).toBe(true));
    const reconciled = calls.find((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/5/reconcile"))!;
    expect(JSON.parse(reconciled.body!)).toEqual({ document_type: "Expense", document_id: 42 });
    await waitFor(() => expect(router.state.location.pathname).toBe("/administration/reconciliation"));
    // L'annonce voyage avec la navigation : le Rapprochement la dit, la région live de la page quittée n'existe plus.
    expect((router.state.location.state as { annonce?: string }).annonce).toBe("Dépense « Godets » créée et rapprochée du mouvement.");
  });

  it("Créer la dépense depuis un mouvement : le retour reprend les filtres du Rapprochement (retour=), jamais une adresse externe", async () => {
    const create = async (back: string) => {
      const calls = stub({
        ecrire: (url, init) =>
          init.method === "POST" && /\/my\/administration\/expenses$/.test(url)
            ? Promise.resolve(new Response(JSON.stringify({ depense: { ...RECORD, id: 42, libelle: "Godets" } }), { status: 201 }))
            : undefined,
      });
      const router = renderPage(`/administration/expenses?record=new&from=5&return_to=${encodeURIComponent(back)}`);
      const form = await screen.findByTestId("formulaire-depense");
      fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
      fireEvent.change(within(form).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "12,50" } });
      fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
      await waitFor(() => expect(calls.some((a) => a.url.endsWith("/administratio/transactions/5/reconcile"))).toBe(true));
      await waitFor(() => expect(router.state.location.pathname).toBe("/administration/reconciliation"));
      return router.state.location.search;
    };
    expect(await create("/administration/reconciliation?q=ferme&month=2026-03")).toBe("?q=ferme&month=2026-03");
    cleanup();
    expect(await create("https://exemple.org/administratif/rapprochement")).toBe("");
  });

  it("Créer la dépense depuis un mouvement : si le rapprochement est refusé, la dépense existe et on l'ouvre avec le message", async () => {
    const calls = stub({
      ecrire: (url, init) => {
        if (init.method === "POST" && /\/my\/administration\/expenses$/.test(url)) return Promise.resolve(new Response(JSON.stringify({ depense: { ...RECORD, id: 42, libelle: "Godets" } }), { status: 201 }));
        if (init.method === "POST" && url.endsWith("/reconcile")) return Promise.resolve(new Response(JSON.stringify({ error: { code: "invalid", messages: ["Ce mouvement est déjà rapproché."] } }), { status: 422 }));
        return undefined;
      },
    });
    const router = renderPage("/administration/expenses?record=new&from=5");
    const form = await screen.findByTestId("formulaire-depense");
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
    fireEvent.change(within(form).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "12,50" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(calls.filter((a) => a.method === "POST" && a.url.endsWith("/expenses")).length).toBe(1));
    await waitFor(() => expect(router.state.location.search).toBe("?record=42"));
    expect(router.state.location.pathname).toBe("/administration/expenses");
    expect(await screen.findByTestId("annonce")).toHaveTextContent(/créée/);
  });

  it("Modifier : le formulaire s'ouvre sur la pièce ; un refus s'affiche et prend le focus", async () => {
    stub({
      ecrire: (url, init) =>
        init.method === "PATCH" && /expenses\/1$/.test(url)
          ? Promise.resolve(new Response(JSON.stringify({ error: { code: "invalid", messages: ["Montant ne se lit pas comme un montant (par exemple 1 234,56)."], champs: { amount_euros: ["x"] } } }), { status: 422 }))
          : undefined,
    });
    const router = renderPage("/administration/expenses?record=1");
    const record = await screen.findByTestId("fiche-depense");
    fireEvent.click(within(record).getByRole("button", { name: "Modifier" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=1&mode=edit"));
    const form = await screen.findByTestId("formulaire-depense");
    expect(within(form).getByRole("textbox", { name: "Objet" })).toHaveValue("Plants de haie");
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    const alert = await within(form).findByRole("alert");
    expect(alert).toHaveTextContent("ne se lit pas comme un montant");
    await waitFor(() => expect(document.activeElement).toBe(alert));
    expect(within(form).getByRole("textbox", { name: "Montant, en euros" })).toHaveAttribute("aria-invalid", "true");

    fireEvent.click(within(form).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Plants de haie"));
  });

  it("des notes que l'éditeur ne sait pas garder : lecture seule avec son message, notes jamais envoyées", async () => {
    const sendings: Record<string, unknown>[] = [];
    stub({
      formValues: { notes_html: "<p>Avant</p>", notes_editable: false },
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/expenses\/1$/.test(url)) return undefined;
        sendings.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ depense: RECORD })));
      },
    });
    renderPage("/administration/expenses?record=1&mode=edit");
    const form = await screen.findByTestId("formulaire-depense");
    expect(within(form).getByText(/ne sait pas garder/)).toBeInTheDocument();
    expect(form.querySelector("[contenteditable]")).toBeNull();
    fireEvent.change(within(form).getByRole("textbox", { name: "Objet" }), { target: { value: "Plants de haie bis" } });
    fireEvent.click(within(form).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(sendings).toHaveLength(1));
    expect(sendings[0]).toMatchObject({ name: "Plants de haie bis" });
    expect(sendings[0]).not.toHaveProperty("notes_html");
    expect(sendings[0]).not.toHaveProperty("notes");
  });

  it("Supprimer : le motif d'une pièce numérotée est exigé, puis le tiroir se ferme", async () => {
    const deletions: string[] = [];
    stub({
      ecrire: (url, init) => {
        if (init.method !== "DELETE" || !/expenses\/1$/.test(url)) return undefined;
        deletions.push(init.body as string);
        return Promise.resolve(new Response(null, { status: 204 }));
      },
    });
    const router = renderPage("/administration/expenses?record=1");
    const record = await screen.findByTestId("fiche-depense");
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer la dépense" }));
    const reason = within(record).getByRole("textbox", { name: /Motif de la suppression/ });
    await waitFor(() => expect(document.activeElement).toBe(reason));
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer définitivement" }));
    expect(within(record).getByRole("alert")).toHaveTextContent("Indique le motif");
    expect(deletions).toHaveLength(0);
    fireEvent.change(reason, { target: { value: "Doublon" } });
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(deletions).toEqual([JSON.stringify({ reason: "Doublon" })]));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Dépense « Plants de haie » supprimée.");
  });

  it("le panneau d'une cellule se ferme sans rien enregistrer quand le focus le quitte ; Entrée enregistre une liste", async () => {
    const fields: unknown[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        fields.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ ligne: rowOf(1, "Plants de haie", { status: { cle: "paid", libelle: "Payée" } }) })));
      },
    });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const row = screen.getAllByTestId("rangee")[0]!;
    fireEvent.click(within(row).getByRole("button", { name: /À payer, modifier statut/ }));
    const panel = screen.getByTestId("panneau-cellule");
    expect(panel).toHaveAttribute("tabindex", "-1");
    const status = await screen.findByRole("combobox", { name: "Statut" });
    fireEvent.change(status, { target: { value: "paid" } });
    // Dans le panneau, il reste ouvert ; vers la page, il se ferme.
    fireEvent.blur(status, { relatedTarget: within(panel).getByRole("button", { name: "Annuler" }) });
    expect(screen.getByTestId("panneau-cellule")).toBeInTheDocument();
    fireEvent.blur(status, { relatedTarget: screen.getByRole("link", { name: "Nouvelle dépense" }) });
    expect(screen.queryByTestId("panneau-cellule")).toBeNull();
    expect(fields).toHaveLength(0);

    // Les flèches changent la liste sans rien envoyer ; Entrée enregistre.
    fireEvent.click(within(row).getByRole("button", { name: /À payer, modifier statut/ }));
    const still = await screen.findByRole("combobox", { name: "Statut" });
    fireEvent.keyDown(still, { key: "ArrowDown" });
    fireEvent.change(still, { target: { value: "paid" } });
    expect(fields).toHaveLength(0);
    fireEvent.keyDown(still, { key: "Enter" });
    await waitFor(() => expect(fields).toEqual([{ field: "status", value: "paid" }]));
  });

  it("une pièce qui quitte le filtre après une cellule : le focus va à la rangée voisine, et c'est dit", async () => {
    const filter = { ...LIST, filtres: { ...LIST.filtres, status: "ready_for_payment" }, lignes: [rowOf(1, "Plants de haie"), rowOf(3, "Graines")], total: 2 };
    stub({
      liste: filter,
      listAfter: { ...filter, lignes: [rowOf(3, "Graines")], total: 1 },
      ecrire: (url) =>
        url.endsWith("/field") ? Promise.resolve(new Response(JSON.stringify({ ligne: rowOf(1, "Plants de haie", { status: { cle: "paid", libelle: "Payée" } }) }))) : undefined,
    });
    renderPage("/administration/expenses?status=ready_for_payment");
    await screen.findByTestId("tableau");
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /À payer, modifier statut/ }));
    const status = await screen.findByRole("combobox", { name: "Statut" });
    fireEvent.change(status, { target: { value: "paid" } });
    fireEvent.submit(screen.getByTestId("panneau-cellule"));
    await waitFor(() => expect(screen.getAllByTestId("rangee")).toHaveLength(1));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Graines »" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (statut) pour « Plants de haie ». Elle ne correspond plus au filtre et quitte la liste.");
  });

  it("Supprimer : le focus va à la rangée voisine ; sans motif à donner, à « Supprimer définitivement »", async () => {
    stub({
      fiche: { ...RECORD, suppression: { possible: true, motif_requis: false, refus: null } },
      listAfter: { ...LIST, lignes: [LIST.lignes[1]!], total: 1 },
      ecrire: (url, init) => (init.method === "DELETE" && /expenses\/1$/.test(url) ? Promise.resolve(new Response(null, { status: 204 })) : undefined),
    });
    renderPage("/administration/expenses?record=1");
    const record = await screen.findByTestId("fiche-depense");
    fireEvent.click(within(record).getByRole("button", { name: "Supprimer la dépense" }));
    const confirm = within(record).getByRole("button", { name: "Supprimer définitivement" });
    await waitFor(() => expect(document.activeElement).toBe(confirm));
    fireEvent.click(confirm);
    await waitFor(() => expect(screen.queryByTestId("fiche-depense")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Papeterie »" })));
    expect(screen.queryByRole("link", { name: "Ouvrir le détail de « Plants de haie »" })).toBeNull();
  });

  it("Retirer une ligne ou un projet : le focus passe à la rangée voisine, puis à « Ajouter … »", async () => {
    stub();
    renderPage("/administration/expenses?record=new");
    const form = await screen.findByTestId("formulaire-depense");
    const add = within(form).getByRole("button", { name: "Ajouter une ligne" });
    fireEvent.click(add);
    fireEvent.click(add);
    const labels = within(form).getAllByRole("textbox", { name: "Libellé de la ligne" });
    fireEvent.change(labels[1]!, { target: { value: "Services" } });
    fireEvent.click(within(form).getAllByRole("button", { name: /^Retirer\s*(la ligne|ce projet|le projet)/ })[0]!);
    await waitFor(() => expect(document.activeElement).toHaveValue("Services"));
    fireEvent.click(within(form).getByRole("button", { name: /^Retirer\s*(la ligne|ce projet|le projet)/ }));
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("button", { name: "Ajouter une ligne" })));

    fireEvent.click(within(form).getByRole("button", { name: "Ajouter un projet" }));
    fireEvent.click(within(form).getByRole("button", { name: /^Retirer\s*(la ligne|ce projet|le projet)/ }));
    await waitFor(() => expect(document.activeElement).toBe(within(form).getByRole("button", { name: "Ajouter un projet" })));
  });

  it("une pièce rapprochée ne se supprime pas, et la fiche le dit", async () => {
    stub({ fiche: { ...RECORD, suppression: { possible: false, motif_requis: true, refus: "rapprochee" } } });
    renderPage("/administration/expenses?record=1");
    const record = await screen.findByTestId("fiche-depense");
    expect(within(record).queryByRole("button", { name: "Supprimer la dépense" })).toBeNull();
    expect(within(record).getByText(/défais d'abord le rapprochement/)).toBeInTheDocument();
  });

  it("au-delà du plafond, la liste le dit ; une liste vide le dit aussi", async () => {
    stub({ liste: { ...LIST, tronque: true, total: 6200 } });
    renderPage("/administration/expenses");
    expect(await screen.findByTestId("plafond")).toHaveTextContent(/5\s000 dépenses les plus récentes sont affichées, sur 6\s200/);
    cleanup();
    vi.unstubAllGlobals();
    stub({ liste: { ...LIST, lignes: [], total: 0, filtres: { ...LIST.filtres, actifs: true } } });
    renderPage("/administration/expenses?q=zzz");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucune dépense ne correspond à ces filtres.");
  });

  it("une longue liste ne dessine que les rangées à l'écran, et dit leur place", async () => {
    const rows = Array.from({ length: 600 }, (_, i) => rowOf(i + 1, `Pièce ${i + 1}`));
    stub({ liste: { ...LIST, lignes: rows, total: 600 } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const lines = screen.getAllByTestId("rangee");
    expect(lines.length).toBeLessThan(200);
    expect(screen.getByTestId("tableau")).toHaveAttribute("aria-rowcount", "602");
    expect(lines[0]).toHaveAttribute("aria-rowindex", "2");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const calls = stub({ grants: [] });
    renderPage("/administration/expenses");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(calls.some((a) => a.url.includes("/my/administration"))).toBe(false);
  });

  it("arrivée depuis un autre écran (Peppol, « Créer la dépense ») : son message est dit, une fois la liste là", async () => {
    stub();
    renderPage({ pathname: "/administration/expenses", state: { annonce: "Dépense créée depuis la facture. Complète le pôle et la catégorie." } });
    await screen.findByTestId("tableau");
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Dépense créée depuis la facture. Complète le pôle et la catégorie."));
  });

  it("J et K passent à la pièce suivante et précédente quand le tiroir en montre une, jamais pendant une saisie", async () => {
    stub();
    const router = renderPage("/administration/expenses?record=1");
    await screen.findByTestId("fiche-depense");
    fireEvent.keyDown(document.body, { key: "j" });
    await waitFor(() => expect(new URLSearchParams(router.state.location.search).get("record")).toBe("2"));
    fireEvent.keyDown(document.body, { key: "j" });
    expect(new URLSearchParams(router.state.location.search).get("record")).toBe("2");
    fireEvent.keyDown(document.body, { key: "k" });
    await waitFor(() => expect(new URLSearchParams(router.state.location.search).get("record")).toBe("1"));
    const field = screen.getByLabelText("Recherche", { selector: "input" });
    fireEvent.keyDown(field, { key: "j" });
    expect(new URLSearchParams(router.state.location.search).get("record")).toBe("1");
  });

  it("J pendant une confirmation de suppression : la confirmation disparaît, aucune autre pièce n'est supprimée", async () => {
    const calls = stub({ fiches: { 1: RECORD, 2: { ...RECORD, id: 2, libelle: "Papeterie", numero: "D-2026-2" } } });
    const router = renderPage("/administration/expenses?record=1");
    await screen.findByTestId("fiche-depense");
    // Les deux fiches sont en cache : passer de l'une à l'autre est immédiat.
    fireEvent.keyDown(document.body, { key: "j" });
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Papeterie" })).toBeInTheDocument());
    fireEvent.keyDown(document.body, { key: "k" });
    await waitFor(() => expect(screen.getByRole("heading", { level: 2, name: "Plants de haie" })).toBeInTheDocument());
    fireEvent.click(within(screen.getByTestId("fiche-depense")).getByRole("button", { name: "Supprimer la dépense" }));
    expect(screen.getByRole("button", { name: "Supprimer définitivement" })).toBeInTheDocument();
    fireEvent.keyDown(document.body, { key: "j" });
    await waitFor(() => expect(new URLSearchParams(router.state.location.search).get("record")).toBe("2"));
    expect(screen.getByRole("heading", { level: 2, name: "Papeterie" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "Supprimer définitivement" })).toBeNull();
    expect(calls.some((a) => a.method === "DELETE")).toBe(false);
  });

  it("J et K ignorent une touche répétée, déjà traitée, ou tapée dans un formulaire ou un champ éditable", async () => {
    stub();
    const router = renderPage("/administration/expenses?record=1");
    await screen.findByTestId("fiche-depense");
    const record = () => new URLSearchParams(router.state.location.search).get("record");
    fireEvent.keyDown(document.body, { key: "j", repeat: true });
    const alreadyProcessed = new KeyboardEvent("keydown", { key: "j", bubbles: true, cancelable: true });
    document.addEventListener("keydown", (e) => e.preventDefault(), { once: true, capture: true });
    document.body.dispatchEvent(alreadyProcessed);
    const form = document.createElement("form");
    const button = document.createElement("button");
    form.append(button);
    document.body.append(form);
    fireEvent.keyDown(button, { key: "j" });
    const editable = document.createElement("div");
    editable.setAttribute("contenteditable", "");
    Object.defineProperty(editable, "isContentEditable", { value: true });
    document.body.append(editable);
    fireEvent.keyDown(editable, { key: "j" });
    expect(record()).toBe("1");
    form.remove();
    editable.remove();
  });

  it("le menu Exercice propose les années, garde la recherche et lâche les filtres de période", async () => {
    const list = { ...LIST, contexte: { ...LIST.contexte, exercices: [{ annee: 2026, cloture: false }, { annee: 2025, cloture: true }] } };
    stub({ liste: list });
    renderPage("/administration/expenses?fiscal_year=2026&q=terreau&quarter=2026-T1&record=1");
    await screen.findByTestId("tableau");
    const menu = screen.getByTestId("exercice");
    fireEvent.click(within(menu).getByRole("button", { name: /Exercice/ }));
    const target = within(menu).getByRole("link", { name: /Exercice 2025/ });
    expect(target).toHaveTextContent("Clôturé");
    const href = new URL(target.getAttribute("href")!, "http://x");
    expect(href.searchParams.get("fiscal_year")).toBe("2025");
    expect(href.searchParams.get("q")).toBe("terreau");
    expect(href.searchParams.get("quarter")).toBeNull();
    expect(href.searchParams.get("record")).toBeNull();
  });

  describe("les filtres retenus d'une visite à l'autre (mémoire partagée avec la v1)", () => {
    const sentFilters = (calls: Call[]) => calls.filter((a) => a.method === "PUT" && a.url.endsWith("/filters/expenses")).map((a) => JSON.parse(a.body!).filtres);

    it("une adresse nue rétablit les filtres retenus, la liste est lue avec eux", async () => {
      const calls = stub({ retained: { q: "terreau", status: "paid" } });
      const router = renderPage("/administration/expenses?fiscal_year=2026");
      await screen.findByTestId("tableau");
      expect(new URLSearchParams(router.state.location.search).get("q")).toBe("terreau");
      expect(new URLSearchParams(router.state.location.search).get("status")).toBe("paid");
      expect(new URLSearchParams(router.state.location.search).get("fiscal_year")).toBe("2026");
      expect(within(screen.getByRole("search", { name: "Filtrer les dépenses" })).getByLabelText("Recherche")).toHaveValue("terreau");
      // La première lecture de la liste porte déjà les filtres : jamais la liste nue.
      const readings = calls.filter((a) => a.method === "GET" && /\/my\/administration\/expenses(\?|$)/.test(a.url));
      expect(readings.length).toBeGreaterThan(0);
      expect(readings.every((a) => a.url.includes("q=terreau") && a.url.includes("status=paid"))).toBe(true);
    });

    it("un trimestre retenu n'est pas remis quand on change d'exercice", async () => {
      stub({ retained: { q: "terreau", quarter: "2025-T4" } });
      const router = renderPage("/administration/expenses?fiscal_year=2025");
      await screen.findByTestId("tableau");
      expect(new URLSearchParams(router.state.location.search).get("q")).toBe("terreau");
      expect(new URLSearchParams(router.state.location.search).get("quarter")).toBeNull();
    });

    it("seul le trimestre est retenu et l'adresse porte un exercice : la liste se charge, la mémoire est vidée", async () => {
      const calls = stub({ retained: { quarter: "2025-T4" } });
      const router = renderPage("/administration/expenses?fiscal_year=2025");
      await screen.findByTestId("tableau");
      expect(router.state.location.search).toBe("?fiscal_year=2025");
      await waitFor(() => expect(sentFilters(calls)).toEqual([{}]));
    });

    it("retour à l'adresse nue, écran monté : les filtres relus sont ceux d'aujourd'hui, pas ceux d'une visite passée", async () => {
      // Une mémoire qui garde ce que le PUT envoie, comme la session.
      const memory: Record<string, string> = { q: "terreau" };
      stub({
        retained: memory,
        ecrire: (url, init) => {
          if (url.includes("/filters/") && init.method === "PUT") {
            for (const c of Object.keys(memory)) delete memory[c];
            Object.assign(memory, JSON.parse(init.body as string).filtres);
          }
          return undefined;
        },
      });
      const router = renderPage("/administration/expenses");
      await screen.findByTestId("tableau");
      expect(new URLSearchParams(router.state.location.search).get("q")).toBe("terreau");
      // La personne efface son filtre : « aucun », retenu.
      await router.navigate("/administration/expenses?filters=aucun");
      await waitFor(() => expect(memory).toEqual({}));
      // Elle revient à l'adresse nue sans quitter l'écran : rien à rétablir.
      await router.navigate("/administration/expenses");
      await screen.findByTestId("tableau");
      // Un rétablissement périmé partirait au rendu qui suit : on le laisse venir.
      await new Promise((r) => setTimeout(r, 100));
      expect(router.state.location.search).toBe("");
    });

    it("des filtres dans l'adresse sont retenus, et le marqueur « aucun » ne rétablit rien", async () => {
      const calls = stub({ retained: { q: "terreau" } });
      const router = renderPage("/administration/expenses?q=outils");
      await screen.findByTestId("tableau");
      await waitFor(() => expect(sentFilters(calls)).toEqual([{ q: "outils" }]));
      expect(calls.some((a) => a.method === "GET" && a.url.includes("/filters/"))).toBe(false);
      expect(router.state.location.search).toBe("?q=outils");

      cleanup();
      const calls2 = stub({ retained: { q: "terreau" } });
      const router2 = renderPage("/administration/expenses?filters=aucun");
      await screen.findByTestId("tableau");
      expect(router2.state.location.search).toBe("?filters=aucun");
      await waitFor(() => expect(sentFilters(calls2)).toEqual([{}]));
    });

    it("l'onglet Tous sans autre filtre dit « aucun » ; « Réinitialiser » aussi et oublie les filtres", async () => {
      const filtered = { ...LIST, filtres: { ...LIST.filtres, q: "terreau", status: "paid", actifs: true } };
      const calls = stub({ liste: filtered });
      const router = renderPage("/administration/expenses?status=paid");
      await screen.findByTestId("tableau");
      fireEvent.click(screen.getByRole("link", { name: /Tous 2/ }));
      await waitFor(() => expect(router.state.location.search).toBe("?filters=aucun"));
      await waitFor(() => expect(sentFilters(calls).at(-1)).toEqual({}));

      await router.navigate("/administration/expenses?q=terreau&status=paid");
      // « Réinitialiser » garde l'onglet (le statut n'est pas un filtre, cf. SANS_FILTRES) : on attend
      // que le lien du nouveau rendu porte l'adresse, sinon le clic part sur celui du rendu d'avant.
      const reset = await screen.findByRole("link", { name: "Réinitialiser les filtres" });
      await waitFor(() => expect(reset).toHaveAttribute("href", "/administration/expenses?status=paid"));
      fireEvent.click(reset);
      await waitFor(() => expect(router.state.location.search).toBe("?status=paid"));
    });
  });
});
