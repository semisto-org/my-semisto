import { QueryClientProvider } from "@tanstack/react-query";
import { cleanup, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { createMemoryRouter, RouterProvider } from "react-router";
import { afterEach, describe, expect, it, vi } from "vitest";
import { makeQueryClient, routes } from "../../app/App";
import type { FicheDepense, LigneDepense, ListeDepenses } from "../../api/administratif";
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
  id, date: "2026-11-20", number: `D-2026-${id}`, allocation: false, supplier: { nom: "Pépinière Exemple", url: "/administratio/fournisseurs/3" }, especes: false,
  name, category: "Plants", poles: [], project: [], amount_excl_vat: 10_000, vat_rate: "6 %", multi_taux: false,
  status: { cle: "ready_for_payment", libelle: "À payer" }, payment_date: null, payment_type: "Virement",
  piece: { etat: "manquant", nombre: 0, url: null }, rapprochements: 0, total_incl_vat: 10_600, ...extra,
});

const LISTE: ListeDepenses = {
  contexte: { structures: [{ id: 1, nom: "Semisto ASBL" }], structure: null, exercice: 2026, exercices: [{ annee: 2026, cloture: false }], admin: false },
  barre: {
    accueil: { cle: "overview", libelle: "Accueil", url: "/app/administratif" },
    groupes: [{ cle: "pieces", libelle: "Pièces", entrees: [{ cle: "expenses", libelle: "Dépenses", url: "/app/administratif/depenses?exercice=2026", badge: 1 }] }],
    reglages: [],
  },
  filtres: {
    status: null, q: null, quarter: null, pole_id: null, project_id: null, montant_min: null, montant_max: null, justificatif: null, sans_justificatif: 1, actifs: false,
    options: { trimestres: [{ cle: "2026-T4", libelle: "T4 2026" }], poles: [{ cle: "aucun", libelle: "Sans pôle" }], projets: [] },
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
  liens: { nouvelle: "/administratio/expenses/new", peppol: "/administratio/peppol_invoices" },
};

const FICHE: FicheDepense = {
  id: 1, numero: "D-2026-1", statut: { cle: "ready_for_payment", libelle: "À payer" }, fournisseur: { nom: "Pépinière Exemple", url: "/administratio/fournisseurs/3" },
  especes: false, libelle: "Plants de haie", ttc_cents: 10_600, ht_cents: 10_000, tva_cents: 600, taux: "6 %", lignes: [], date_facture: "2026-11-20", date_paiement: null,
  categorie: "Plants", poles: [], structure: null, ventilation: [{ projet: "Forêt comestible d'Erpent", montant_cents: 10_000 }], justificatifs: [], justificatif_requis: true,
  mouvements: [], soldee: false, liens: { page: "/administratio/expenses/1", modifier: "/administratio/expenses/1/edit", dupliquer: "/administratio/expenses/new?dupliquer=1" },
};

type Appel = { url: string; method: string; body?: string };

function stub({ grants = ["administratio"], liste = LISTE, ficheEnAttente = false }: { grants?: string[]; liste?: ListeDepenses; ficheEnAttente?: boolean } = {}) {
  const appels: Appel[] = [];
  vi.stubGlobal(
    "fetch",
    vi.fn().mockImplementation((url: string, init?: RequestInit) => {
      appels.push({ url, method: init?.method ?? "GET", body: init?.body as string | undefined });
      const ok = (corps: unknown, s = 200) => Promise.resolve(new Response(JSON.stringify(corps), { status: s }));
      if (url.endsWith("/me")) return ok(me(grants));
      const sommaire = repondreSommaireVide(url);
      if (sommaire) return sommaire;
      if (url.includes("/my/administratif/colonnes/")) {
        const corps = init?.body ? JSON.parse(init.body as string) : null;
        return ok({ colonnes: corps ? { ...liste.colonnes, ordre: corps.order, masquees: corps.hidden, defaut: false } : liste.colonnes });
      }
      if (/\/my\/administratif\/depenses\/\d+/.test(url)) return ficheEnAttente ? new Promise(() => {}) : ok({ depense: FICHE });
      if (url.includes("/my/administratif/depenses")) return ok({ administratif_depenses: liste });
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

describe("Administratif, Dépenses", () => {
  afterEach(() => {
    cleanup();
    vi.unstubAllGlobals();
  });

  it("le tableau : colonnes visibles dans l'ordre choisi, cellules lisibles, totaux en pied", async () => {
    stub();
    renderPage("/administratif/depenses");
    await screen.findByTestId("tableau");
    expect(screen.getByRole("heading", { level: 1, name: "Dépenses" })).toBeInTheDocument();
    expect(entetes()).toEqual(["Date", "N° pièce", "Fournisseur", "Libellé", "Catégorie", "Pôles", "Projet", "TVA", "Statut", "Payée le", "Pièce", "TTC"]);
    const [plants, papeterie] = screen.getAllByTestId("rangee");
    expect(within(plants!).getByRole("link", { name: "Plants de haie" })).toHaveAttribute("href", "/administratif/depenses?piece=1");
    expect(within(plants!).getByText("20/11/2026")).toBeInTheDocument();
    expect(within(plants!).getByText("Manquant")).toBeInTheDocument();
    expect(within(papeterie!).getByRole("link", { name: /2 justificatifs/ })).toHaveAttribute("target", "_blank");
    expect(within(papeterie!).getByText("Espèces")).toBeInTheDocument();
    const pied = screen.getByTestId("pied");
    expect(pied).toHaveTextContent("Total · 2 dépenses");
    expect(pied.textContent).toMatch(/212,00\s?€/);
    expect(screen.getByRole("link", { name: "Nouvelle dépense" })).toHaveAttribute("href", "/administratio/expenses/new");
    // La barre : l'entrée Dépenses est l'écran courant.
    expect(within(screen.getByRole("navigation", { name: "Sections d'Administratif" })).getByRole("link", { name: /^Dépenses/ })).toHaveAttribute("aria-current", "page");
  });

  it("les onglets et les filtres : des liens et un formulaire, rien ne part en changeant une liste", async () => {
    const appels = stub();
    const router = renderPage("/administratif/depenses?exercice=2026");
    await screen.findByTestId("tableau");
    const onglets = screen.getByRole("navigation", { name: "Statut des dépenses" });
    expect(within(onglets).getByRole("link", { name: "Tous 2" })).toHaveAttribute("aria-current", "page");
    fireEvent.click(within(onglets).getByRole("link", { name: "À payer 1" }));
    await waitFor(() => expect(router.state.location.search).toBe("?exercice=2026&status=ready_for_payment"));

    const avant = appels.length;
    fireEvent.change(screen.getByLabelText("Période"), { target: { value: "2026-T4" } });
    expect(router.state.location.search).toBe("?exercice=2026&status=ready_for_payment");
    fireEvent.change(screen.getByLabelText("Au moins"), { target: { value: "12.345,67" } });
    expect(appels.length).toBe(avant);
    fireEvent.click(screen.getByRole("button", { name: "Filtrer" }));
    await waitFor(() => expect(router.state.location.search).toContain("quarter=2026-T4"));
    expect(new URLSearchParams(router.state.location.search).get("montant_min")).toBe("12.345,67");
    await waitFor(() => expect(appels.some((a) => a.url.includes("quarter=2026-T4") && a.url.includes("montant_min="))).toBe(true));

    fireEvent.click(screen.getByRole("link", { name: /Sans justificatif/ }));
    await waitFor(() => expect(router.state.location.search).toContain("justificatif=manquant"));
  });

  it("le menu Colonnes : afficher, ordonner, retenu en arrière-plan, annoncé", async () => {
    const appels = stub();
    renderPage("/administratif/depenses");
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

  it("le tiroir : la fiche s'ouvre par le lien, se ferme par Fermer et rend le focus", async () => {
    stub();
    const router = renderPage("/administratif/depenses");
    await screen.findByTestId("tableau");
    const lien = screen.getByRole("link", { name: "Plants de haie" });
    lien.focus();
    fireEvent.click(lien);
    const fiche = await screen.findByTestId("fiche-depense");
    expect(screen.getByRole("dialog", { name: "Plants de haie" })).toBeInTheDocument();
    expect(within(fiche).getByText(/HT 100,00\s?€ · TVA 6,00\s?€ \(6 %\)/)).toBeInTheDocument();
    expect(within(fiche).getByText("Justificatif manquant.")).toBeInTheDocument();
    expect(within(fiche).getByText(/Forêt comestible d'Erpent/)).toBeInTheDocument();
    expect(within(fiche).getByRole("link", { name: "Modifier" })).toHaveAttribute("href", "/administratio/expenses/1/edit");
    expect(screen.getAllByTestId("rangee")[0]).toHaveAttribute("aria-current", "true");

    fireEvent.click(within(fiche).getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(screen.queryByTestId("fiche-depense")).toBeNull());
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Plants de haie" })));
  });

  it("le menu Colonnes se ferme par Échap (sans aller plus loin) et quand le focus le quitte", async () => {
    stub();
    renderPage("/administratif/depenses");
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
    renderPage("/administratif/depenses");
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
    renderPage("/administratif/depenses");
    await screen.findByTestId("tableau");
    const tete = within(screen.getByTestId("pied")).getByRole("rowheader");
    expect(tete).toHaveTextContent(/Total · 2 dépenses/);
    expect(tete).toHaveTextContent(/212,00\s?€/);
  });

  it("le tiroir porte le libellé de la rangée pendant le chargement ; ouvert d'une cellule, il rend le focus au lien de la rangée", async () => {
    stub({ ficheEnAttente: true });
    const router = renderPage("/administratif/depenses");
    await screen.findByTestId("tableau");
    (document.activeElement as HTMLElement | null)?.blur();
    fireEvent.click(within(screen.getAllByTestId("rangee")[0]!).getByText("Plants"));
    expect(await screen.findByRole("dialog", { name: "Plants de haie" })).toBeInTheDocument();
    expect(screen.getByText("Chargement…")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Fermer" }));
    await waitFor(() => expect(router.state.location.search).toBe(""));
    await waitFor(() => expect(document.activeElement).toBe(screen.getByRole("link", { name: "Plants de haie" })));
  });

  it("au-delà du plafond, la liste le dit ; une liste vide le dit aussi", async () => {
    stub({ liste: { ...LISTE, tronque: true, total: 6200 } });
    renderPage("/administratif/depenses");
    expect(await screen.findByTestId("plafond")).toHaveTextContent(/5\s000 dépenses les plus récentes sont affichées, sur 6\s200/);
    cleanup();
    vi.unstubAllGlobals();
    stub({ liste: { ...LISTE, lignes: [], total: 0, filtres: { ...LISTE.filtres, actifs: true } } });
    renderPage("/administratif/depenses?q=zzz");
    expect(await screen.findByTestId("liste-vide")).toHaveTextContent("Aucune dépense ne correspond à ces filtres.");
  });

  it("une longue liste ne dessine que les rangées à l'écran, et dit leur place", async () => {
    const lignes = Array.from({ length: 600 }, (_, i) => ligne(i + 1, `Pièce ${i + 1}`));
    stub({ liste: { ...LISTE, lignes, total: 600 } });
    renderPage("/administratif/depenses");
    await screen.findByTestId("tableau");
    const rangees = screen.getAllByTestId("rangee");
    expect(rangees.length).toBeLessThan(200);
    expect(screen.getByTestId("tableau")).toHaveAttribute("aria-rowcount", "602");
    expect(rangees[0]).toHaveAttribute("aria-rowindex", "2");
  });

  it("sans la lentille : l'accès réservé, sans requête", async () => {
    const appels = stub({ grants: [] });
    renderPage("/administratif/depenses");
    expect(await screen.findByRole("alert")).toHaveTextContent("Accès réservé");
    expect(appels.some((a) => a.url.includes("/my/administratif"))).toBe(false);
  });
});
