import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheDepense, FormulaireDepense, LigneDepense, ListeDepenses } from "../../api/administratif";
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
  date: "Date", number: "N° pièce", allocation: "Ventilée", supplier: "Fournisseur", name: "Libellé", category: "Catégorie", poles: "Pôles",
  project: "Projet", amount_excl_vat: "Montant HTVA", vat_rate: "TVA", status: "Statut", payment_date: "Payée le", payment_type: "Mode de paiement",
  piece: "Pièce", total_incl_vat: "TTC",
};

const ligne = (id: number, name: string, extra: Partial<LigneDepense> = {}): LigneDepense => ({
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

const LISTE: ListeDepenses = {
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
    libelles: LIBELLES,
  },
  lignes: [
    ligne(1, "Plants de haie"),
    ligne(2, "Papeterie", { status: { cle: "paid", libelle: "Payée" }, piece: { etat: "present", nombre: 2, url: "/rails/active_storage/blobs/x/f.pdf" }, rapprochements: 1, supplier: null, especes: true }),
  ],
  total: 2,
  plafond: 5000,
  tronque: false,
  totaux: { amount_excl_vat: 20_000, total_incl_vat: 21_200 },
  aucune: false,
  peppol_a_traiter: 0,
  liens: { nouvelle: "/app/administration/expenses?record=new", peppol: "/app/administration/peppol" },
};
import { trouverDialogue } from "../../test/attentes";

const FICHE: FicheDepense = {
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
const PROJETS = [
  { libelle: "Design", options: [{ cle: "9", libelle: "Jardin Exemple" }] },
  { libelle: "Standard", options: [{ cle: "10", libelle: "Forêt comestible d'Erpent" }] },
];

type Appel = { url: string; method: string; body?: string };

const FORMULAIRE: FormulaireDepense = {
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

type Ecriture = (url: string, init: RequestInit) => Promise<Response> | undefined;

function stub({
  grants = ["administratio"],
  liste = LISTE,
  ficheEnAttente = false,
  fiche = FICHE,
  ecrire,
  listeApres,
  retenus = {},
  valeursFormulaire = {},
  fiches,
}: { valeursFormulaire?: Partial<FormulaireDepense["valeurs"]>; fiches?: Record<number, FicheDepense>; retenus?: Record<string, string>; grants?: string[]; liste?: ListeDepenses; ficheEnAttente?: boolean; fiche?: FicheDepense; ecrire?: Ecriture; listeApres?: ListeDepenses } = {}) {
  const appels: Appel[] = [];
  // Après une écriture, la liste relue peut changer (une pièce quitte le filtre).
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
      if (url.includes("/my/administration/expenses/form")) {
        const id = new URL(url, "http://x").searchParams.get("id");
        return ok({ formulaire: id ? { ...FORMULAIRE, valeurs: { ...FORMULAIRE.valeurs, id: Number(id), name: "Plants de haie", amount_euros: "100,00", ...valeursFormulaire } } : FORMULAIRE });
      }
      if (url.includes("/my/administration/columns/")) {
        const corps = init?.body ? JSON.parse(init.body as string) : null;
        return ok({ colonnes: corps ? { ...liste.colonnes, ordre: corps.order, masquees: corps.hidden, defaut: false } : liste.colonnes });
      }
      if (/\/my\/administration\/expenses\/\d+/.test(url)) return ficheEnAttente ? new Promise(() => {}) : ok({ depense: fiches?.[Number(url.match(/expenses\/(\d+)/)![1])] ?? fiche });
      if (url.includes("/my/administration/expenses")) return ok({ administratif_depenses: ecrit && listeApres ? listeApres : liste });
      return ok({});
    }),
  );
  return appels;
}

function renderPage(entree: string | { pathname: string; search?: string; state?: unknown }) {
  const router = createMemoryRouter(routes, { initialEntries: [entree] });
  render(
    <QueryClientProvider client={makeQueryClient()}>
      <RouterProvider router={router} />
    </QueryClientProvider>,
  );
  return router;
}

// Les en-têtes des colonnes choisies (sans celle de l'icône d'ouverture).
const entetes = () =>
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
    expect(entetes()).toEqual(["Date", "N° pièce", "Fournisseur", "Libellé", "Catégorie", "Pôles", "Projet", "TVA", "Statut", "Payée le", "Pièce", "TTC"]);
    const [plants, papeterie] = screen.getAllByTestId("rangee");
    expect(within(plants!).getByRole("link", { name: "Plants de haie" })).toHaveAttribute("href", "/administration/expenses?record=1");
    expect(within(plants!).getByText("20/11/2026")).toBeInTheDocument();
    expect(within(plants!).getByText("Manquant")).toBeInTheDocument();
    expect(within(papeterie!).getByRole("link", { name: /2 justificatifs/ })).toHaveAttribute("target", "_blank");
    expect(within(papeterie!).getByText("Espèces")).toBeInTheDocument();
    const pied = screen.getByTestId("pied");
    expect(pied).toHaveTextContent("Total · 2 dépenses");
    expect(pied.textContent).toMatch(/212,00\s?€/);
    expect(screen.getByRole("link", { name: "Nouvelle dépense" })).toHaveAttribute("href", "/administration/expenses?record=new");
    // La barre : l'entrée Dépenses est l'écran courant.
    expect(within(screen.getByRole("navigation", { name: "Sections d'Administratif" })).getByRole("link", { name: /^Dépenses/ })).toHaveAttribute("aria-current", "page");
  });

  it("les onglets et les filtres : des liens et un formulaire, rien ne part en changeant une liste", async () => {
    const appels = stub();
    const router = renderPage("/administration/expenses?fiscal_year=2026");
    await screen.findByTestId("tableau");
    const onglets = screen.getByRole("navigation", { name: "Statut des dépenses" });
    expect(within(onglets).getByRole("link", { name: "Tous 2" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(within(onglets).getByRole("link", { name: "À payer 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?fiscal_year=2026&status=ready_for_payment"));

    const avant = appels.length;
    fireEvent.change(screen.getByLabelText("Période"), { target: { value: "2026-T4" } });
    expect(router.state.location.search).toBe("?fiscal_year=2026&status=ready_for_payment");
    fireEvent.change(screen.getByLabelText("Au moins"), { target: { value: "12.345,67" } });
    expect(appels.length).toBe(avant);
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("quarter=2026-T4"));
    expect(new URLSearchParams(router.state.location.search).get("amount_min")).toBe("12.345,67");
    await waitFor(() => expect(appels.some((a) => a.url.includes("quarter=2026-T4") && a.url.includes("amount_min="))).toBe(true));

    fireEvent.click(screen.getByRole("link", { name: /Sans justificatif/ }));
    await waitFor(() => expect(router.state.location.search).toContain("receipt=manquant"));
  });

  it("le menu Colonnes : afficher, ordonner, retenu en arrière-plan, annoncé", async () => {
    const appels = stub();
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const bouton = screen.getByRole("button", { name: /Colonnes/ });
    expect(bouton).toHaveTextContent("3 masquées");
    fireEvent.click(bouton);
    fireEvent.click(screen.getByRole("checkbox", { name: "Montant HTVA" }));
    await waitFor(() => expect(entetes()).toContain("Montant HTVA"));
    expect(screen.getByRole("checkbox", { name: /Libellé/ })).toBeDisabled();

    const monter = screen.getByRole("button", { name: "Monter Libellé" });
    monter.focus();
    fireEvent.click(monter);
    await waitFor(() => expect(entetes().indexOf("Libellé")).toBe(2));
    // Le bouton suit sa colonne : le focus reste dessus.
    expect(document.activeElement).toBe(monter);
    expect(screen.getByRole("button", { name: "Monter Date" })).toHaveAttribute("aria-disabled", "true");

    await waitFor(() => expect(screen.getByText("Colonnes enregistrées.")).toBeInTheDocument());
    const envois = appels.filter((a) => a.method === "PATCH");
    expect(envois).toHaveLength(2);
    const dernier = JSON.parse(envois[1]!.body!);
    expect(dernier.hidden).toEqual(["allocation", "payment_type"]);
    expect(dernier.order.indexOf("name")).toBe(3);
  });

  it("la fiche montre les justificatifs en grand (image, PDF), avec des onglets de pièce à partir de deux", async () => {
    const fiche = {
      ...FICHE,
      justificatif_requis: false,
      justificatifs: [
        { id: 5, nom: "facture.pdf", url: "/rails/active_storage/blobs/a/facture.pdf", type: "application/pdf" },
        { id: 6, nom: "photo.png", url: "/rails/active_storage/blobs/b/photo.png", type: "image/png" },
      ],
    };
    stub({ fiche });
    renderPage("/administration/expenses?record=1");
    const visionneuse = await screen.findByTestId("visionneuse");
    expect(within(visionneuse).getByTitle("facture.pdf")).toHaveAttribute("src", "/rails/active_storage/blobs/a/facture.pdf");
    fireEvent.click(within(visionneuse).getByRole("button", { name: "Pièce 2 : photo.png" }));
    expect(within(visionneuse).getByRole("img", { name: "photo.png" })).toHaveAttribute("src", "/rails/active_storage/blobs/b/photo.png");
    expect(within(visionneuse).getByRole("button", { name: "Pièce 2 : photo.png" })).toHaveAttribute("aria-pressed", "true");
  });

  it("le tiroir : la fiche s'ouvre par le lien, se ferme par Fermer et rend le focus", async () => {
    stub();
    const router = renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const lien = screen.getByRole("link", { name: "Plants de haie" });
    lien.focus();
    fireEvent.click(lien);
    const fiche = await screen.findByTestId("fiche-depense");
    expect(screen.getByRole("dialog", { name: "Plants de haie" })).toBeInTheDocument();
    expect(within(fiche).getByText(/HT 100,00\s?€ · TVA 6,00\s?€ \(6 %\)/)).toBeInTheDocument();
    expect(within(fiche).getByText("Justificatif manquant.")).toBeInTheDocument();
    expect(within(fiche).getByText(/Forêt comestible d'Erpent/)).toBeInTheDocument();
    expect(within(fiche).getByRole("button", { name: "Modifier" })).toBeInTheDocument();
    expect(within(within(fiche).getByTestId("journal")).getByText("Modifiée")).toBeInTheDocument();
    expect(screen.getAllByTestId("rangee")[0]).toHaveAttribute("aria-current", "true");

    fireEvent.click(within(fiche).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(screen.queryByTestId("fiche-depense")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Plants de haie" })));
  });

  it("le menu Colonnes se ferme par Échap (sans aller plus loin) et quand le focus le quitte", async () => {
    stub();
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const bouton = screen.getByRole("button", { name: /Colonnes/ });
    fireEvent.click(bouton);
    const surDocument = vi.fn();
    document.addEventListener("keydown", surDocument);
    fireEvent.keyDown(screen.getByRole("checkbox", { name: "Date" }), { key: "Escape" });
    document.removeEventListener("keydown", surDocument);
    expect(screen.queryByRole("heading", { name: "Colonnes du tableau" })).toBeNull();
    expect(document.activeElement).toBe(bouton);
    expect(surDocument).not.toHaveBeenCalled();

    fireEvent.click(bouton);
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
    const panneau = screen.getByRole("heading", { name: "Colonnes du tableau" }).parentElement!;
    const libelle = within(panneau).getByText("Montant HTVA");
    // Comme le navigateur : un clic sur un texte donne le focus à son premier
    // ancêtre focalisable, ou à rien (et le menu se fermerait).
    const cible = libelle.closest<HTMLElement>("[tabindex]");
    fireEvent.blur(screen.getByRole("button", { name: /Colonnes/ }), { relatedTarget: cible });
    cible?.focus();
    fireEvent.click(libelle);
    await waitFor(() => expect(entetes()).toContain("Montant HTVA"));
    expect(screen.getByRole("heading", { name: "Colonnes du tableau" })).toBeInTheDocument();
    expect(panneau).toHaveAttribute("tabindex", "-1");
  });

  it("le pied nomme sa rangée sans effacer le total de la première colonne", async () => {
    const colonnes = { ...LISTE.colonnes, ordre: ["total_incl_vat", ...LISTE.colonnes.ordre.filter((c) => c !== "total_incl_vat")] };
    stub({ liste: { ...LISTE, colonnes } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const tete = within(screen.getByTestId("pied")).getByRole("rowheader");
    expect(tete).toHaveTextContent(/Total · 2 dépenses/);
    expect(tete).toHaveTextContent(/212,00\s?€/);
  });

  it("le tiroir porte le libellé de la rangée pendant le chargement ; ouvert d'une cellule, il rend le focus au lien de la rangée", async () => {
    stub({ ficheEnAttente: true });
    const router = renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    (document.activeElement as HTMLElement | null)?.blur();
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByText("D-2026-1"));
    expect(await trouverDialogue("Plants de haie")).toBeInTheDocument();
    expect(screen.getByText("Chargement…")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Plants de haie »" })));
  });

  it("chaque rangée s'ouvre par l'icône en tête ; les comptes rapprochés se lisent par leur logo et leur nom", async () => {
    const stripe = { id: 5, nom: "Stripe", logo: "stripe", fond: "#635bff", lettres: null };
    const caisse = { id: 6, nom: "Caisse", logo: "caisse", fond: null, lettres: null };
    stub({ liste: { ...LISTE, lignes: [ligne(1, "Plants de haie", { rapprochements: 2, comptes: [stripe, caisse] })] } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("link", { name: "Ouvrir le détail de « Plants de haie »" })).toHaveAttribute("href", "/administration/expenses?record=1");
    const rapprochement = screen.getByTestId("rapprochement");
    expect(rapprochement).toHaveAccessibleName("Rapprochée de 2 mouvements (Stripe et Caisse)");
    expect(rapprochement).toHaveAttribute("href", "/administration/expenses?record=1");
    expect(rapprochement.querySelectorAll("svg[data-logo]")).toHaveLength(2);
  });

  it("une dépense d'un exercice clôturé : ses cellules figées le disent (infobulle), seules les libres s'ouvrent", async () => {
    const libres = ["status", "payment_date", "payment_type", "project_id", "pole_id"];
    stub({ liste: { ...LISTE, lignes: [ligne(1, "Plants de haie", { cloture: { exercice: "2025", libres } })] } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const rangee = screen.getAllByTestId("rangee")[0]!;
    expect(within(rangee).queryByRole("button", { name: /modifier catégorie/ })).toBeNull();
    expect(within(rangee).queryByRole("button", { name: /modifier date/ })).toBeNull();
    expect(within(rangee).getAllByTitle("Exercice 2025 clôturé : ce champ est figé").length).toBeGreaterThan(0);
    expect(within(rangee).getByRole("button", { name: /modifier statut/ })).toBeInTheDocument();
    expect(within(rangee).getByRole("button", { name: /modifier pôles/ })).toBeInTheDocument();
  });

  it("une cellule se modifie sur place : rien ne part avant Enregistrer, le focus revient, c'est annoncé", async () => {
    const champs: { field: string; value: unknown }[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        const corps = JSON.parse(init.body as string);
        champs.push(corps);
        return Promise.resolve(new Response(JSON.stringify({ ligne: ligne(1, "Plants de haie", { category: corps.value, status: { cle: "paid", libelle: "Payée" } }) })));
      },
    });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const rangee = screen.getAllByTestId("rangee")[0]!;

    // Un choix dans une liste n'enregistre rien.
    fireEvent.click(within(rangee).getByRole("button", { name: /À payer, modifier statut/ }));
    const statut = await screen.findByRole("combobox", { name: "Statut" });
    await waitFor(() => expect(document.activeElement).toBe(statut));
    fireEvent.change(statut, { target: { value: "paid" } });
    expect(champs).toHaveLength(0);
    // Échap annule et rend le focus à la cellule.
    fireEvent.keyDown(statut, { key: "Escape" });
    expect(screen.queryByTestId("panneau-cellule")).toBeNull();
    await waitFor(() => expect(document.activeElement).toBe(within(rangee).getByRole("button", { name: /À payer, modifier statut/ })));

    const bouton = within(rangee).getByRole("button", { name: /Plants, modifier catégorie/ });
    fireEvent.click(bouton);
    const panneau = screen.getByRole("group", { name: "Modifier catégorie" });
    const champ = within(panneau).getByRole("combobox", { name: "Catégorie" });
    fireEvent.change(champ, { target: { value: "Outils" } });
    fireEvent.submit(panneau);
    await waitFor(() => expect(champs).toEqual([{ field: "category", value: "Outils" }]));
    await waitFor(() => expect(screen.queryByTestId("panneau-cellule")).toBeNull());
    await waitFor(() => expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (catégorie) pour « Plants de haie »."));
    await waitFor(() => expect(document.activeElement).toBe(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /modifier catégorie/ })));
  });

  it("une cellule refusée garde la saisie et dit pourquoi ; un montant se tape en texte", async () => {
    let reponse: (r: Response) => void = () => {};
    stub({
      ecrire: (url) =>
        url.endsWith("/field")
          ? new Promise<Response>((ok) => {
              reponse = ok;
            })
          : undefined,
    });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getAllByRole("button", { name: /modifier ttc/ })[0]!);
    const panneau = screen.getByRole("group", { name: "Modifier ttc" });
    const montant = within(panneau).getByRole("textbox", { name: "TTC" });
    expect(montant).toHaveAttribute("type", "text");
    expect(montant).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(montant, { target: { value: "12.345,67" } });
    fireEvent.submit(panneau);
    expect(within(panneau).getByRole("button", { name: "Enregistrement…" })).toHaveAttribute("aria-disabled", "true");
    reponse(new Response(JSON.stringify({ error: { code: "fiscal_year_closed", messages: ["Exercice 2025 clôturé"], field: "total_incl_vat" } }), { status: 422 }));
    expect(await within(panneau).findByRole("alert")).toHaveTextContent("Cet exercice est clôturé");
    expect(montant).toHaveValue("12.345,67");
    expect(montant).toHaveAttribute("aria-invalid", "true");
  });

  it("Nouvelle dépense : le formulaire dans le tiroir, le montant avec ses milliers, puis la fiche", async () => {
    const envois: { url: string; corps: Record<string, unknown> }[] = [];
    stub({
      ecrire: (url, init) => {
        if (!/\/my\/administration\/expenses$/.test(url)) return undefined;
        envois.push({ url, corps: JSON.parse(init.body as string) });
        return Promise.resolve(new Response(JSON.stringify({ depense: { ...FICHE, id: 42, libelle: "Godets" } }), { status: 201 }));
      },
    });
    const router = renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    fireEvent.click(screen.getByRole("link", { name: "Nouvelle dépense" }));
    const formulaire = await screen.findByTestId("formulaire-depense");
    expect(screen.getByRole("dialog", { name: "Nouvelle dépense" })).toBeInTheDocument();
    await waitFor(() => expect(document.activeElement).toBe(within(formulaire).getByRole("textbox", { name: "Objet" })));
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
    const montant = within(formulaire).getByRole("textbox", { name: "Montant, en euros" });
    expect(montant).toHaveAttribute("inputmode", "decimal");
    fireEvent.change(montant, { target: { value: "12.345,67" } });
    fireEvent.click(within(formulaire).getByRole("radio", { name: "TVA comprise" }));
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]!.corps).toMatchObject({ name: "Godets", amount_euros: "12.345,67", vat_included: true, vat_rate: "21" });
    await waitFor(() => expect(router.state.location.search).toBe("?record=42"));
    expect(await screen.findByTestId("fiche-depense")).toBeInTheDocument();
    expect(screen.getByTestId("annonce")).toHaveTextContent("Dépense « Godets » créée.");
  });

  it("Créer la dépense depuis un mouvement : le formulaire est lu avec le mouvement, la dépense est créée puis rapprochée, et on revient au rapprochement", async () => {
    const appels = stub({
      ecrire: (url, init) =>
        init.method === "POST" && /\/my\/administration\/expenses$/.test(url)
          ? Promise.resolve(new Response(JSON.stringify({ depense: { ...FICHE, id: 42, libelle: "Godets" } }), { status: 201 }))
          : undefined,
    });
    const router = renderPage("/administration/expenses?record=new&from=5");
    const formulaire = await screen.findByTestId("formulaire-depense");
    expect(appels.some((a) => a.url.includes("/expenses/form") && a.url.includes("from_transaction=5"))).toBe(true);
    expect(screen.getByRole("dialog", { name: "Nouvelle dépense depuis un mouvement" })).toBeInTheDocument();
    expect(screen.getByTestId("depuis-mouvement")).toBeInTheDocument();
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "12,50" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.some((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/5/reconcile"))).toBe(true));
    const rapproche = appels.find((a) => a.method === "POST" && a.url.endsWith("/administratio/transactions/5/reconcile"))!;
    expect(JSON.parse(rapproche.body!)).toEqual({ document_type: "Expense", document_id: 42 });
    await waitFor(() => expect(router.state.location.pathname).toBe("/administration/reconciliation"));
    // L'annonce voyage avec la navigation : le Rapprochement la dit, la région live de la page quittée n'existe plus.
    expect((router.state.location.state as { annonce?: string }).annonce).toBe("Dépense « Godets » créée et rapprochée du mouvement.");
  });

  it("Créer la dépense depuis un mouvement : le retour reprend les filtres du Rapprochement (retour=), jamais une adresse externe", async () => {
    const creer = async (retour: string) => {
      const appels = stub({
        ecrire: (url, init) =>
          init.method === "POST" && /\/my\/administration\/expenses$/.test(url)
            ? Promise.resolve(new Response(JSON.stringify({ depense: { ...FICHE, id: 42, libelle: "Godets" } }), { status: 201 }))
            : undefined,
      });
      const router = renderPage(`/administration/expenses?record=new&from=5&return_to=${encodeURIComponent(retour)}`);
      const formulaire = await screen.findByTestId("formulaire-depense");
      fireEvent.change(within(formulaire).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
      fireEvent.change(within(formulaire).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "12,50" } });
      fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
      await waitFor(() => expect(appels.some((a) => a.url.endsWith("/administratio/transactions/5/reconcile"))).toBe(true));
      await waitFor(() => expect(router.state.location.pathname).toBe("/administration/reconciliation"));
      return router.state.location.search;
    };
    expect(await creer("/administration/reconciliation?q=ferme&month=2026-03")).toBe("?q=ferme&month=2026-03");
    cleanup();
    expect(await creer("https://exemple.org/administratif/rapprochement")).toBe("");
  });

  it("Créer la dépense depuis un mouvement : si le rapprochement est refusé, la dépense existe et on l'ouvre avec le message", async () => {
    const appels = stub({
      ecrire: (url, init) => {
        if (init.method === "POST" && /\/my\/administration\/expenses$/.test(url)) return Promise.resolve(new Response(JSON.stringify({ depense: { ...FICHE, id: 42, libelle: "Godets" } }), { status: 201 }));
        if (init.method === "POST" && url.endsWith("/reconcile")) return Promise.resolve(new Response(JSON.stringify({ error: { code: "invalid", messages: ["Ce mouvement est déjà rapproché."] } }), { status: 422 }));
        return undefined;
      },
    });
    const router = renderPage("/administration/expenses?record=new&from=5");
    const formulaire = await screen.findByTestId("formulaire-depense");
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Objet" }), { target: { value: "Godets" } });
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Montant, en euros" }), { target: { value: "12,50" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(appels.filter((a) => a.method === "POST" && a.url.endsWith("/expenses")).length).toBe(1));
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
    const fiche = await screen.findByTestId("fiche-depense");
    fireEvent.click(within(fiche).getByRole("button", { name: "Modifier" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=1&mode=edit"));
    const formulaire = await screen.findByTestId("formulaire-depense");
    expect(within(formulaire).getByRole("textbox", { name: "Objet" })).toHaveValue("Plants de haie");
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    const alerte = await within(formulaire).findByRole("alert");
    expect(alerte).toHaveTextContent("ne se lit pas comme un montant");
    await waitFor(() => expect(document.activeElement).toBe(alerte));
    expect(within(formulaire).getByRole("textbox", { name: "Montant, en euros" })).toHaveAttribute("aria-invalid", "true");

    fireEvent.click(within(formulaire).getByRole("button", { name: "Annuler" }));
    await waitFor(() => expect(router.state.location.search).toBe("?record=1"));
    await waitFor(() => expect(document.activeElement).toHaveAccessibleName("Plants de haie"));
  });

  it("des notes que l'éditeur ne sait pas garder : lecture seule avec son message, notes jamais envoyées", async () => {
    const envois: Record<string, unknown>[] = [];
    stub({
      valeursFormulaire: { notes_html: "<p>Avant</p>", notes_editable: false },
      ecrire: (url, init) => {
        if (init.method !== "PATCH" || !/expenses\/1$/.test(url)) return undefined;
        envois.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ depense: FICHE })));
      },
    });
    renderPage("/administration/expenses?record=1&mode=edit");
    const formulaire = await screen.findByTestId("formulaire-depense");
    expect(within(formulaire).getByText(/ne sait pas garder/)).toBeInTheDocument();
    expect(formulaire.querySelector("[contenteditable]")).toBeNull();
    fireEvent.change(within(formulaire).getByRole("textbox", { name: "Objet" }), { target: { value: "Plants de haie bis" } });
    fireEvent.click(within(formulaire).getByRole("button", { name: "Enregistrer" }));
    await waitFor(() => expect(envois).toHaveLength(1));
    expect(envois[0]).toMatchObject({ name: "Plants de haie bis" });
    expect(envois[0]).not.toHaveProperty("notes_html");
    expect(envois[0]).not.toHaveProperty("notes");
  });

  it("Supprimer : le motif d'une pièce numérotée est exigé, puis le tiroir se ferme", async () => {
    const suppressions: string[] = [];
    stub({
      ecrire: (url, init) => {
        if (init.method !== "DELETE" || !/expenses\/1$/.test(url)) return undefined;
        suppressions.push(init.body as string);
        return Promise.resolve(new Response(null, { status: 204 }));
      },
    });
    const router = renderPage("/administration/expenses?record=1");
    const fiche = await screen.findByTestId("fiche-depense");
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer la dépense" }));
    const motif = within(fiche).getByRole("textbox", { name: /Motif de la suppression/ });
    await waitFor(() => expect(document.activeElement).toBe(motif));
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer définitivement" }));
    expect(within(fiche).getByRole("alert")).toHaveTextContent("Indique le motif");
    expect(suppressions).toHaveLength(0);
    fireEvent.change(motif, { target: { value: "Doublon" } });
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer définitivement" }));
    await waitFor(() => expect(suppressions).toEqual([JSON.stringify({ reason: "Doublon" })]));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Dépense « Plants de haie » supprimée.");
  });

  it("le panneau d'une cellule se ferme sans rien enregistrer quand le focus le quitte ; Entrée enregistre une liste", async () => {
    const champs: unknown[] = [];
    stub({
      ecrire: (url, init) => {
        if (!url.endsWith("/field")) return undefined;
        champs.push(JSON.parse(init.body as string));
        return Promise.resolve(new Response(JSON.stringify({ ligne: ligne(1, "Plants de haie", { status: { cle: "paid", libelle: "Payée" } }) })));
      },
    });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const rangee = screen.getAllByTestId("rangee")[0]!;
    fireEvent.click(within(rangee).getByRole("button", { name: /À payer, modifier statut/ }));
    const panneau = screen.getByTestId("panneau-cellule");
    expect(panneau).toHaveAttribute("tabindex", "-1");
    const statut = await screen.findByRole("combobox", { name: "Statut" });
    fireEvent.change(statut, { target: { value: "paid" } });
    // Dans le panneau, il reste ouvert ; vers la page, il se ferme.
    fireEvent.blur(statut, { relatedTarget: within(panneau).getByRole("button", { name: "Annuler" }) });
    expect(screen.getByTestId("panneau-cellule")).toBeInTheDocument();
    fireEvent.blur(statut, { relatedTarget: screen.getByRole("link", { name: "Nouvelle dépense" }) });
    expect(screen.queryByTestId("panneau-cellule")).toBeNull();
    expect(champs).toHaveLength(0);

    // Les flèches changent la liste sans rien envoyer ; Entrée enregistre.
    fireEvent.click(within(rangee).getByRole("button", { name: /À payer, modifier statut/ }));
    const encore = await screen.findByRole("combobox", { name: "Statut" });
    fireEvent.keyDown(encore, { key: "ArrowDown" });
    fireEvent.change(encore, { target: { value: "paid" } });
    expect(champs).toHaveLength(0);
    fireEvent.keyDown(encore, { key: "Enter" });
    await waitFor(() => expect(champs).toEqual([{ field: "status", value: "paid" }]));
  });

  it("une pièce qui quitte le filtre après une cellule : le focus va à la rangée voisine, et c'est dit", async () => {
    const filtre = { ...LISTE, filtres: { ...LISTE.filtres, status: "ready_for_payment" }, lignes: [ligne(1, "Plants de haie"), ligne(3, "Graines")], total: 2 };
    stub({
      liste: filtre,
      listeApres: { ...filtre, lignes: [ligne(3, "Graines")], total: 1 },
      ecrire: (url) =>
        url.endsWith("/field") ? Promise.resolve(new Response(JSON.stringify({ ligne: ligne(1, "Plants de haie", { status: { cle: "paid", libelle: "Payée" } }) }))) : undefined,
    });
    renderPage("/administration/expenses?status=ready_for_payment");
    await screen.findByTestId("tableau");
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByRole("button", { name: /À payer, modifier statut/ }));
    const statut = await screen.findByRole("combobox", { name: "Statut" });
    fireEvent.change(statut, { target: { value: "paid" } });
    fireEvent.submit(screen.getByTestId("panneau-cellule"));
    await waitFor(() => expect(screen.getAllByTestId("rangee")).toHaveLength(1));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Graines »" })));
    expect(screen.getByTestId("annonce")).toHaveTextContent("Modification enregistrée (statut) pour « Plants de haie ». Elle ne correspond plus au filtre et quitte la liste.");
  });

  it("Supprimer : le focus va à la rangée voisine ; sans motif à donner, à « Supprimer définitivement »", async () => {
    stub({
      fiche: { ...FICHE, suppression: { possible: true, motif_requis: false, refus: null } },
      listeApres: { ...LISTE, lignes: [LISTE.lignes[1]!], total: 1 },
      ecrire: (url, init) => (init.method === "DELETE" && /expenses\/1$/.test(url) ? Promise.resolve(new Response(null, { status: 204 })) : undefined),
    });
    renderPage("/administration/expenses?record=1");
    const fiche = await screen.findByTestId("fiche-depense");
    fireEvent.click(within(fiche).getByRole("button", { name: "Supprimer la dépense" }));
    const confirmer = within(fiche).getByRole("button", { name: "Supprimer définitivement" });
    await waitFor(() => expect(document.activeElement).toBe(confirmer));
    fireEvent.click(confirmer);
    await waitFor(() => expect(screen.queryByTestId("fiche-depense")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Ouvrir le détail de « Papeterie »" })));
    expect(screen.queryByRole("link", { name: "Ouvrir le détail de « Plants de haie »" })).toBeNull();
  });

  it("Retirer une ligne ou un projet : le focus passe à la rangée voisine, puis à « Ajouter … »", async () => {
    stub();
    renderPage("/administration/expenses?record=new");
    const formulaire = await screen.findByTestId("formulaire-depense");
    const ajouter = within(formulaire).getByRole("button", { name: "Ajouter une ligne" });
    fireEvent.click(ajouter);
    fireEvent.click(ajouter);
    const libelles = within(formulaire).getAllByRole("textbox", { name: "Libellé de la ligne" });
    fireEvent.change(libelles[1]!, { target: { value: "Services" } });
    fireEvent.click(within(formulaire).getAllByRole("button", { name: /^Retirer\s*(la ligne|ce projet|le projet)/ })[0]!);
    await waitFor(() => expect(document.activeElement).toHaveValue("Services"));
    fireEvent.click(within(formulaire).getByRole("button", { name: /^Retirer\s*(la ligne|ce projet|le projet)/ }));
    await waitFor(() => expect(document.activeElement).toBe(within(formulaire).getByRole("button", { name: "Ajouter une ligne" })));

    fireEvent.click(within(formulaire).getByRole("button", { name: "Ajouter un projet" }));
    fireEvent.click(within(formulaire).getByRole("button", { name: /^Retirer\s*(la ligne|ce projet|le projet)/ }));
    await waitFor(() => expect(document.activeElement).toBe(within(formulaire).getByRole("button", { name: "Ajouter un projet" })));
  });

  it("une pièce rapprochée ne se supprime pas, et la fiche le dit", async () => {
    stub({ fiche: { ...FICHE, suppression: { possible: false, motif_requis: true, refus: "rapprochee" } } });
    renderPage("/administration/expenses?record=1");
    const fiche = await screen.findByTestId("fiche-depense");
    expect(within(fiche).queryByRole("button", { name: "Supprimer la dépense" })).toBeNull();
    expect(within(fiche).getByText(/défais d'abord le rapprochement/)).toBeInTheDocument();
  });

  it("au-delà du plafond, la liste le dit ; une liste vide le dit aussi", async () => {
    stub({ liste: { ...LISTE, tronque: true, total: 6200 } });
    renderPage("/administration/expenses");
    expect(await screen.findByTestId("plafond")).toHaveTextContent(/5\s000 dépenses les plus récentes sont affichées, sur 6\s200/);
    cleanup();
    vi.unstubAllGlobals();
    stub({ liste: { ...LISTE, lignes: [], total: 0, filtres: { ...LISTE.filtres, actifs: true } } });
    renderPage("/administration/expenses?q=zzz");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucune dépense ne correspond à ces filtres.");
  });

  it("une longue liste ne dessine que les rangées à l'écran, et dit leur place", async () => {
    const lignes = Array.from({ length: 600 }, (_, i) => ligne(i + 1, `Pièce ${i + 1}`));
    stub({ liste: { ...LISTE, lignes, total: 600 } });
    renderPage("/administration/expenses");
    await screen.findByTestId("tableau");
    const rangees = screen.getAllByTestId("rangee");
    expect(rangees.length).toBeLessThan(200);
    expect(screen.getByTestId("tableau")).toHaveAttribute("aria-rowcount", "602");
    expect(rangees[0]).toHaveAttribute("aria-rowindex", "2");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administration/expenses");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administration"))).toBe(false);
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
    const champ = screen.getByLabelText("Recherche", { selector: "input" });
    fireEvent.keyDown(champ, { key: "j" });
    expect(new URLSearchParams(router.state.location.search).get("record")).toBe("1");
  });

  it("J pendant une confirmation de suppression : la confirmation disparaît, aucune autre pièce n'est supprimée", async () => {
    const appels = stub({ fiches: { 1: FICHE, 2: { ...FICHE, id: 2, libelle: "Papeterie", numero: "D-2026-2" } } });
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
    expect(appels.some((a) => a.method === "DELETE")).toBe(false);
  });

  it("J et K ignorent une touche répétée, déjà traitée, ou tapée dans un formulaire ou un champ éditable", async () => {
    stub();
    const router = renderPage("/administration/expenses?record=1");
    await screen.findByTestId("fiche-depense");
    const piece = () => new URLSearchParams(router.state.location.search).get("record");
    fireEvent.keyDown(document.body, { key: "j", repeat: true });
    const dejaTraitee = new KeyboardEvent("keydown", { key: "j", bubbles: true, cancelable: true });
    document.addEventListener("keydown", (e) => e.preventDefault(), { once: true, capture: true });
    document.body.dispatchEvent(dejaTraitee);
    const formulaire = document.createElement("form");
    const bouton = document.createElement("button");
    formulaire.append(bouton);
    document.body.append(formulaire);
    fireEvent.keyDown(bouton, { key: "j" });
    const editable = document.createElement("div");
    editable.setAttribute("contenteditable", "");
    Object.defineProperty(editable, "isContentEditable", { value: true });
    document.body.append(editable);
    fireEvent.keyDown(editable, { key: "j" });
    expect(piece()).toBe("1");
    formulaire.remove();
    editable.remove();
  });

  it("le menu Exercice propose les années, garde la recherche et lâche les filtres de période", async () => {
    const liste = { ...LISTE, contexte: { ...LISTE.contexte, exercices: [{ annee: 2026, cloture: false }, { annee: 2025, cloture: true }] } };
    stub({ liste });
    renderPage("/administration/expenses?fiscal_year=2026&q=terreau&quarter=2026-T1&record=1");
    await screen.findByTestId("tableau");
    const menu = screen.getByTestId("exercice");
    fireEvent.click(within(menu).getByRole("button", { name: /Exercice/ }));
    const cible = within(menu).getByRole("link", { name: /Exercice 2025/ });
    expect(cible).toHaveTextContent("Clôturé");
    const href = new URL(cible.getAttribute("href")!, "http://x");
    expect(href.searchParams.get("fiscal_year")).toBe("2025");
    expect(href.searchParams.get("q")).toBe("terreau");
    expect(href.searchParams.get("quarter")).toBeNull();
    expect(href.searchParams.get("record")).toBeNull();
  });

  describe("les filtres retenus d'une visite à l'autre (mémoire partagée avec la v1)", () => {
    const filtresEnvoyes = (appels: Appel[]) => appels.filter((a) => a.method === "PUT" && a.url.endsWith("/filters/expenses")).map((a) => JSON.parse(a.body!).filtres);

    it("une adresse nue rétablit les filtres retenus, la liste est lue avec eux", async () => {
      const appels = stub({ retenus: { q: "terreau", status: "paid" } });
      const router = renderPage("/administration/expenses?fiscal_year=2026");
      await screen.findByTestId("tableau");
      expect(new URLSearchParams(router.state.location.search).get("q")).toBe("terreau");
      expect(new URLSearchParams(router.state.location.search).get("status")).toBe("paid");
      expect(new URLSearchParams(router.state.location.search).get("fiscal_year")).toBe("2026");
      expect(within(screen.getByRole("search", { name: "Filtrer les dépenses" })).getByLabelText("Recherche")).toHaveValue("terreau");
      // La première lecture de la liste porte déjà les filtres : jamais la liste nue.
      const lectures = appels.filter((a) => a.method === "GET" && /\/my\/administration\/expenses(\?|$)/.test(a.url));
      expect(lectures.length).toBeGreaterThan(0);
      expect(lectures.every((a) => a.url.includes("q=terreau") && a.url.includes("status=paid"))).toBe(true);
    });

    it("un trimestre retenu n'est pas remis quand on change d'exercice", async () => {
      stub({ retenus: { q: "terreau", quarter: "2025-T4" } });
      const router = renderPage("/administration/expenses?fiscal_year=2025");
      await screen.findByTestId("tableau");
      expect(new URLSearchParams(router.state.location.search).get("q")).toBe("terreau");
      expect(new URLSearchParams(router.state.location.search).get("quarter")).toBeNull();
    });

    it("seul le trimestre est retenu et l'adresse porte un exercice : la liste se charge, la mémoire est vidée", async () => {
      const appels = stub({ retenus: { quarter: "2025-T4" } });
      const router = renderPage("/administration/expenses?fiscal_year=2025");
      await screen.findByTestId("tableau");
      expect(router.state.location.search).toBe("?fiscal_year=2025");
      await waitFor(() => expect(filtresEnvoyes(appels)).toEqual([{}]));
    });

    it("retour à l'adresse nue, écran monté : les filtres relus sont ceux d'aujourd'hui, pas ceux d'une visite passée", async () => {
      // Une mémoire qui garde ce que le PUT envoie, comme la session.
      const memoire: Record<string, string> = { q: "terreau" };
      stub({
        retenus: memoire,
        ecrire: (url, init) => {
          if (url.includes("/filters/") && init.method === "PUT") {
            for (const c of Object.keys(memoire)) delete memoire[c];
            Object.assign(memoire, JSON.parse(init.body as string).filtres);
          }
          return undefined;
        },
      });
      const router = renderPage("/administration/expenses");
      await screen.findByTestId("tableau");
      expect(new URLSearchParams(router.state.location.search).get("q")).toBe("terreau");
      // La personne efface son filtre : « aucun », retenu.
      await router.navigate("/administration/expenses?filters=aucun");
      await waitFor(() => expect(memoire).toEqual({}));
      // Elle revient à l'adresse nue sans quitter l'écran : rien à rétablir.
      await router.navigate("/administration/expenses");
      await screen.findByTestId("tableau");
      // Un rétablissement périmé partirait au rendu qui suit : on le laisse venir.
      await new Promise((r) => setTimeout(r, 100));
      expect(router.state.location.search).toBe("");
    });

    it("des filtres dans l'adresse sont retenus, et le marqueur « aucun » ne rétablit rien", async () => {
      const appels = stub({ retenus: { q: "terreau" } });
      const router = renderPage("/administration/expenses?q=outils");
      await screen.findByTestId("tableau");
      await waitFor(() => expect(filtresEnvoyes(appels)).toEqual([{ q: "outils" }]));
      expect(appels.some((a) => a.method === "GET" && a.url.includes("/filters/"))).toBe(false);
      expect(router.state.location.search).toBe("?q=outils");

      cleanup();
      const appels2 = stub({ retenus: { q: "terreau" } });
      const routeur2 = renderPage("/administration/expenses?filters=aucun");
      await screen.findByTestId("tableau");
      expect(routeur2.state.location.search).toBe("?filters=aucun");
      await waitFor(() => expect(filtresEnvoyes(appels2)).toEqual([{}]));
    });

    it("l'onglet Tous sans autre filtre dit « aucun » ; « Réinitialiser » aussi et oublie les filtres", async () => {
      const filtree = { ...LISTE, filtres: { ...LISTE.filtres, q: "terreau", status: "paid", actifs: true } };
      const appels = stub({ liste: filtree });
      const router = renderPage("/administration/expenses?status=paid");
      await screen.findByTestId("tableau");
      fireEvent.click(screen.getByRole("link", { name: /Tous 2/ }));
      await waitFor(() => expect(router.state.location.search).toBe("?filters=aucun"));
      await waitFor(() => expect(filtresEnvoyes(appels).at(-1)).toEqual({}));

      await router.navigate("/administration/expenses?q=terreau&status=paid");
      // « Réinitialiser » garde l'onglet (le statut n'est pas un filtre, cf. SANS_FILTRES) : on attend
      // que le lien du nouveau rendu porte l'adresse, sinon le clic part sur celui du rendu d'avant.
      const reinitialiser = await screen.findByRole("link", { name: "Réinitialiser les filtres" });
      await waitFor(() => expect(reinitialiser).toHaveAttribute("href", "/administration/expenses?status=paid"));
      fireEvent.click(reinitialiser);
      await waitFor(() => expect(router.state.location.search).toBe("?status=paid"));
    });
  });
});
